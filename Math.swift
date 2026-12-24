import Foundation
import Security

/// What api.frankfurter.dev returns, plus when we stored it.
/// Every rate is relative to EUR, so one fetch covers every pair.
struct RateSet: Codable, Equatable {
    let date: String                // ECB rate date, "2026-10-28"
    var rates: [String: Double]     // ["USD": 1.08, ...]
    var fetchedAt: Date?            // absent from the API, set when cached
    var vndDate: String?            // currency-api's date for the VND rate, nil until it has answered once

    /// VND is the one rate not from the ECB. A failed VND fetch keeps the cached
    /// rate and date, so the "currency left the list" reset does not wipe a VND row.
    mutating func addVND(_ quote: VNDQuote?, keeping cached: RateSet?) {
        rates["VND"] = quote?.eur.vnd ?? cached?.rates["VND"]
        vndDate = quote?.date ?? cached?.vndDate
    }
}

/// One row of the panel. The id lets SwiftUI tell rows apart when a middle one
/// is removed; the amount is kept as typed, expression and all.
/// Public only because Swift wants Array's RawRepresentable conformance below
/// public, and that conformance names this type.
public struct Conversion: Codable, Equatable, Identifiable {
    public var id = UUID()
    var input = "100"
    var from = "USD"
    var to = "EUR"
    var more: [String]?     // further targets; Optional so rows stored by 2.1 still decode
    var codes: [String] { [from, to] + (more ?? []) }   // every currency the row shows
    var drawnMore: [String] { (more ?? []).filter { $0 != to } }
}

extension Array where Element == Conversion {
    /// A row by id, never by position: a removed row's text field reads and
    /// writes once more as it ends editing, and by position that traps.
    subscript(keeping row: Conversion) -> Conversion {
        get { first { $0.id == row.id } ?? row }
        set { if let i = firstIndex(where: { $0.id == row.id }) { self[i] = newValue } }
    }
}

/// Lets @AppStorage keep the whole row list as one JSON string.
extension Array: @retroactive RawRepresentable where Element == Conversion {
    /// nil for an empty list as well as a corrupt one, so @AppStorage falls back
    /// to its default row and the panel never opens with no rows at all.
    public init?(rawValue: String) {
        guard let rows = try? JSONDecoder().decode([Conversion].self, from: Data(rawValue.utf8)),
              !rows.isEmpty else { return nil }
        self = rows
    }

    public var rawValue: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }
}

/// A conversion as it stood when saved, results formatted then, so a later rate
/// does not rewrite it. On users' disks: new fields must be Optional.
struct Past: Codable, Equatable {
    let conversion: Conversion
    let results: [String]       // "92.00 EUR", To first, then the further targets
}

extension Past {
    /// nil for a row not worth keeping: half-typed, or no target with a rate.
    init?(_ row: Conversion, rates: [String: Double]?) {
        guard let rates, let amount = evaluate(row.input) else { return nil }
        let targets = [row.to] + row.drawnMore   // as drawn
        let results = targets.compactMap { code in
            convert(amount, from: row.from, to: code, rates: rates).map { "\(formatAmount($0, code)) \(code)" }
        }
        guard !results.isEmpty else { return nil }
        self.init(conversion: row, results: results)
    }
}

/// Newest first, five at most; the same input and currencies replace the older entry.
func remember(_ past: Past, in history: [Past]) -> [Past] {
    let new = past.conversion
    let others = history.filter {
        let old = $0.conversion
        return (old.input, old.from, old.to) != (new.input, new.from, new.to)
            || old.drawnMore != new.drawnMore
    }
    return Array(([past] + others).prefix(5))
}

/// Saves the rows the user edited, in panel order, so the lowest ends up newest.
func remember(_ rows: [Conversion], edited: Set<UUID>, rates: [String: Double]?, in history: [Past]) -> [Past] {
    rows.filter { edited.contains($0.id) }
        .compactMap { Past($0, rates: rates) }
        .reduce(history) { remember($1, in: $0) }
}

/// Empty for no data and for corrupt data alike.
func decodeHistory(_ data: Data) -> [Past] {
    (try? JSONDecoder().decode([Past].self, from: data)) ?? []
}

/// Shown until the first fetch answers; after that the live rate table decides,
/// because the ECB does drop currencies (BGN left when Bulgaria joined the euro).
let fallbackCurrencies = ["AUD", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP",
                          "HKD", "HUF", "IDR", "ILS", "INR", "ISK", "JPY", "KRW", "MXN",
                          "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB",
                          "TRY", "USD", "VND", "ZAR"]

func currencyName(_ code: String) -> String {
    Locale.current.localizedString(forCurrencyCode: code) ?? code
}

/// The two fields we need from api.github.com/repos/.../releases/latest.
struct LatestRelease: Codable, Equatable {
    let tagName: String
    let htmlUrl: String

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlUrl = "html_url"
    }
}

/// What latest.currency-api.pages.dev/v1/currencies/eur.json sends, cut down to
/// the one rate read from it. Keys there are lower case.
struct VNDQuote: Decodable {
    let date: String
    let eur: Leg
    struct Leg: Decodable { let vnd: Double }
}

struct UpdateError: Error {
    let reason: String
}

/// True only when `candidate` is validly signed and meets the designated
/// requirement of `reference`: for a Developer ID build, the same bundle
/// identifier signed by the same team. Any error counts as a mismatch, and an
/// ad-hoc build's requirement is its own hash, so nothing else ever matches it.
func signatureMatches(candidate: URL, reference: URL) -> Bool {
    var ref: SecStaticCode?, new: SecStaticCode?, requirement: SecRequirement?
    guard SecStaticCodeCreateWithPath(reference as CFURL, [], &ref) == errSecSuccess, let ref,
          SecCodeCopyDesignatedRequirement(ref, [], &requirement) == errSecSuccess, let requirement,
          SecStaticCodeCreateWithPath(candidate as CFURL, [], &new) == errSecSuccess, let new
    else { return false }
    let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
    return SecStaticCodeCheckValidity(new, flags, requirement) == errSecSuccess
}

/// True when the code at `url` is signed with a team ID, as a Developer ID build
/// is. Platform binaries, ad-hoc builds and missing code have none.
func hasTeamID(_ url: URL) -> Bool {
    var code: SecStaticCode?, info: CFDictionary?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
          SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
    else { return false }
    return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil
}

/// Unpacks the release zip next to `app` and swaps it in. Anything not signed
/// like the running app is refused, so a tampered download cannot replace it,
/// and so is a bundle older than `tag`, so an old signed build attached to a
/// new release cannot downgrade it; every failure throws before the bundle on
/// disk is touched.
func replaceApp(at app: URL, withZip zip: URL, tag: String) async throws {
    let files = FileManager.default
    // On the app's own volume, so the final swap is a rename, not a copy.
    let dir = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                            appropriateFor: app, create: true)
    defer { try? files.removeItem(at: dir) }

    let (download, _) = try await URLSession.shared.download(from: zip)
    let archive = dir.appendingPathComponent("update.zip")
    try files.moveItem(at: download, to: archive)

    let ditto = Process()
    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    ditto.arguments = ["-x", "-k", archive.path, dir.path]
    ditto.standardError = FileHandle.nullDevice
    try ditto.run()
    ditto.waitUntilExit()   // ponytail: blocks a pool thread for the unzip, a second at most
    let new = dir.appendingPathComponent("CurrencyPop.app")  // release.sh zips this name, not the copy's
    // Also what a failed unzip ends in: missing or partial code never matches.
    guard signatureMatches(candidate: new, reference: app) else {
        throw UpdateError(reason: "ditto exited \(ditto.terminationStatus); the download is not a CurrencyPop.app signed like this app")
    }
    // NSDictionary, not Bundle(url:), which caches by path.
    let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
    let version = info?["CFBundleShortVersionString"] as? String
    guard let version, !isNewer(tag, than: version) else {
        throw UpdateError(reason: "the download is version \(version ?? "none"), older than \(tag)")
    }
    _ = try files.replaceItemAt(app, withItemAt: new)
}

/// Compares "v1.10" against "1.9" numerically, component by component, so the
/// tenth release does not look older than the ninth the way a string compare
/// would have it. Anything unparseable counts as not newer.
func isNewer(_ tag: String, than current: String) -> Bool {
    func parts(_ s: String) -> [Int] {
        s.drop(while: { !$0.isNumber }).split(separator: ".").map { Int($0) ?? 0 }
    }
    let new = parts(tag), old = parts(current)
    for i in 0 ..< max(new.count, old.count) {
        let a = i < new.count ? new[i] : 0
        let b = i < old.count ? old[i] : 0
        if a != b { return a > b }
    }
    return false
}

/// One number as typed, with `.`, `,` and apostrophes in whatever role the typist
/// meant, rewritten to the plain "1234.56" form the evaluate regex admits.
///
/// - `’` or `'`: always grouping, as Swiss locales write it, so a `.` or `,`
///   beside it is the decimal mark ("1’234.50", "1'234,5").
/// - Both `.` and `,` present: the last one is the decimal mark ("1.234,56", "1,234.56").
/// - One mark, more than once: grouping ("1.000.000").
/// - One mark, once, after one to three digits and before exactly three
///   ("1.250"): ambiguous, so the locale decides. Its grouping separator means 1250, anything else 1.25.
///   Three-decimal currencies (KWD, BHD) are where this guesses wrong for
///   people whose locale groups with that mark; the "= …" hint shows the reading.
/// - One mark, once, anywhere else: decimal ("12,5", "0.125", "1234.567").
///
/// Groups are threes, or also "12,34,567" where the locale groups that way.
///
/// Anything malformed, a misplaced grouping mark included, comes out still
/// malformed, for the regex to reject.
func normalizeNumber(_ token: String, locale: Locale = .current) -> String {
    // What may stand before a grouping mark: one to three digits, not a lone or
    // leading 0. "0.125" and "1234.567" can only be decimals.
    let isGroupLead = { (s: Substring) in (1...3).contains(s.count) && s.first != "0" }
    let hasApostrophe = token.contains { "’'".contains($0) }
    let dots = token.filter { $0 == "." }.count
    let commas = token.filter { $0 == "," }.count
    let decimal: Character?
    if hasApostrophe || dots > 0 && commas > 0 {
        decimal = token.last(where: { $0 == "." || $0 == "," })
    } else if dots + commas == 0 || dots > 1 || commas > 1 {
        decimal = nil
    } else {
        let mark: Character = dots == 1 ? "." : ","
        let parts = token.split(separator: mark, omittingEmptySubsequences: false)
        decimal = isGroupLead(parts[0]) && parts[1].count == 3
            && locale.groupingSeparator == String(mark) ? nil : mark
    }
    let decimalIndex = decimal.flatMap { token.lastIndex(of: $0) } ?? token.endIndex
    let whole = token[..<decimalIndex], fraction = token[decimalIndex...].dropFirst()
    let groups = whole.split(omittingEmptySubsequences: false) {
        (hasApostrophe ? "’'" : ".,").contains($0) && $0 != decimal
    }
    // Misplaced marks must not vanish, or "1..5" and ".500" would quietly become
    // 15 and 500. Returned as typed, such a token always fails the regex.
    let isGrouped = {
        guard isGroupLead(groups[0]), groups.last?.count == 3 else { return false }
        let middle = groups.dropFirst().dropLast()
        if middle.allSatisfy({ $0.count == 3 }) { return true }
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal   // secondaryGroupingSize reads 0 until this is set
        return f.secondaryGroupingSize == 2 && groups[0].count <= 2
            && middle.allSatisfy { $0.count == 2 }
            && groups.joined(separator: f.groupingSeparator) == whole
    }
    guard groups.count == 1 || isGrouped() else { return token }
    return groups.joined() + (decimal == nil ? "" : "." + fraction)
}

/// "1250+300*2" -> 1850. nil while the expression is incomplete or malformed.
///
/// NSExpression raises an Objective-C exception on bad syntax that Swift cannot
/// catch, and a field being typed into is malformed on most keystrokes, so the
/// regex is the whole safety story: only a complete flat expression reaches it.
func evaluate(_ raw: String) -> Double? {
    let s = raw.filter { !$0.isWhitespace }
        .replacing(#/[^-+*\/]+/#) { normalizeNumber(String($0.output)) }
    guard s.range(of: #"^[0-9]+(\.[0-9]+)?([-+*/][0-9]+(\.[0-9]+)?)*$"#,
                  options: .regularExpression) != nil else { return nil }

    // NSExpression does integer division on integer literals ("100/3" -> 33),
    // so give every whole number a decimal point first.
    let decimals = s.replacingOccurrences(of: #"(?<![.0-9])([0-9]+)(?![.0-9])"#,
                                          with: "$1.0", options: .regularExpression)
    let value = (NSExpression(format: decimals)
        .expressionValue(with: nil, context: nil) as? NSNumber)?.doubleValue
    return value.flatMap { $0.isFinite ? $0 : nil }
}

/// Cross rate through whatever currency the rate table is based on.
func convert(_ amount: Double, from: String, to: String, rates: [String: Double]) -> Double? {
    guard let f = rates[from], let t = rates[to], f != 0 else { return nil }
    return amount / f * t
}

/// What the currency's minor unit is: 2 for USD and DKK, 0 for VND and JPY,
/// 3 for KWD. Foundation already knows, so there is no table to keep current.
func fractionDigits(_ code: String) -> Int {
    let f = NumberFormatter()
    f.numberStyle = .currency
    f.currencyCode = code
    return f.maximumFractionDigits
}

/// Grouped, with the decimals the currency actually has.
///
/// Keying this on the size of the number instead — the obvious shortcut, since
/// nobody wants two decimals on a dong total — silently rounded 1234.56 DKK to
/// 1235, on screen and on the clipboard.
func formatAmount(_ value: Double, _ code: String) -> String {
    let digits = fractionDigits(code)
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = digits
    f.minimumFractionDigits = digits
    return f.string(from: value as NSNumber) ?? "—"
}

/// The "= …" hint beside the amount: the currency's own decimals, or up to two
/// when the typed amount has them. formatAmount would round 1,25 JPY to "1",
/// hiding exactly the reading the hint is there to show.
func formatReading(_ value: Double, _ code: String) -> String {
    let digits = fractionDigits(code)
    return value.formatted(.number.precision(.fractionLength(digits...max(digits, 2))))
}

/// A single unit rate, where the interesting digits sit further right.
func formatRate(_ value: Double) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = value >= 100 ? 2 : (value >= 1 ? 4 : 6)
    f.minimumFractionDigits = 2
    return f.string(from: value as NSNumber) ?? "—"
}

/// "2026-10-28" -> "28 Oct". The ECB publishes dates, not timestamps.
func shortDate(_ iso: String) -> String {
    let parts = iso.split(separator: "-")
    guard parts.count == 3, let month = Int(parts[1]), (1...12).contains(month),
          let day = Int(parts[2]) else { return iso }
    let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                  "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return "\(day) \(months[month - 1])"
}

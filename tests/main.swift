import Foundation

// Run with: ./build.sh test
// Digit-only comparisons where a formatter is involved, so the checks pass
// under any locale's grouping and decimal separators.

var failures = 0

func check(_ passed: Bool, _ label: String) {
    print(passed ? "ok   \(label)" : "FAIL \(label)")
    if !passed { failures += 1 }
}

func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.001) -> Bool {
    guard let a else { return false }
    return abs(a - b) < tolerance
}

// evaluate: the arithmetic the amount field has to survive
check(evaluate("100") == 100, "a plain number")
check(evaluate("1250+300*2") == 1850, "precedence: 300*2 before the +")
check(near(evaluate("100/3"), 33.3333), "no integer division")
check(evaluate("12.5*4") == 50, "decimals")
check(evaluate(" 20 + 5 ") == 25, "spaces ignored")

// evaluate: everything that must come back nil instead of crashing
check(evaluate("1250+") == nil, "half-typed expression")
check(evaluate("") == nil, "empty field")
check(evaluate("+") == nil, "operator alone")
check(evaluate("1++2") == nil, "doubled operator")
check(evaluate("(1+2)*3") == nil, "parentheses are out of scope, not a crash")
check(evaluate("1+%d") == nil, "format specifier")
check(evaluate("10%3") == nil, "percent")
check(evaluate("rm -rf /") == nil, "junk")
check(evaluate("1/0") == nil, "division by zero")

// separators: people type "." and "," both ways round
let danish = Locale(identifier: "da_DK"), american = Locale(identifier: "en_US")
check(evaluate("1.234,56") == 1234.56, "both marks: the last one is the decimal")
check(evaluate("1,234.56") == 1234.56, "both marks, the other way round")
check(evaluate("1.000.000") == 1_000_000, "one mark repeated is grouping")
check(evaluate("1,000,000") == 1_000_000, "commas repeated are grouping")
check(evaluate("12,5") == 12.5, "decimal comma")
check(evaluate("12.5") == 12.5, "decimal point")
check(normalizeNumber("1,2345", locale: american) == "1.2345", "four digits after one mark is decimal")
check(normalizeNumber("1.250", locale: danish) == "1250", "1.250 is grouping where . groups")
check(normalizeNumber("1.250", locale: american) == "1.250", "1.250 is decimal where . is the decimal")
check(normalizeNumber("1,250", locale: danish) == "1.250", "1,250 is decimal where , is the decimal")
check(normalizeNumber("1,250", locale: american) == "1250", "1,250 is grouping where , groups")
check(near(evaluate("1.250,5+10"), 1260.5), "separators inside an expression")
check(evaluate("12,5*2+1,234.5") == 1259.5, "mixed styles across numbers")
check(evaluate("1,2.3,4") == nil, "a decimal mark twice is rejected")
check(evaluate("1,234.567.8") == nil && evaluate("1.234,567,8") == nil, "a decimal mark twice is rejected after valid groups too")
check(evaluate("12,") == nil, "a trailing mark is half-typed")
check(evaluate(",5") == nil, "a leading decimal mark is rejected as before")
check(normalizeNumber(".500", locale: danish) == ".500", "a leading mark is never grouping")
check(evaluate("1..5") == nil, "a doubled mark is a typo, not grouping")
check(evaluate("1.2,3") == nil, "grouping needs three digits after it")
check(evaluate("1.5.2") == nil, "every group needs three digits")
check(evaluate("1,0000,000") == nil, "a group of four after a grouping mark is malformed")
check(evaluate("1,000,000.5") == 1_000_000.5, "valid grouping with a decimal still reads")
check(normalizeNumber("0.125", locale: danish) == "0.125", "a lone 0 is never grouped")
check(normalizeNumber("0,125", locale: american) == "0.125", "a lone 0 is never grouped, comma side")
check(normalizeNumber("1234.567", locale: danish) == "1234.567", "four digits before a mark is not grouping")
check(evaluate("1234.567.890") == nil, "a first group longer than three is malformed")
check(evaluate("10.000.000") == 10_000_000, "a two-digit first group is still grouping")
// main rejected this for the comma; reading the comma must not let the digits through
check(evaluate("1,٢٣٤") == nil, "non-ASCII digits after a mark are rejected too")

// Swiss and Indian grouping: a copied result has to paste back in
let indian = Locale(identifier: "en_IN")
for id in ["de_CH", "en_CH", "lmo_IT", "en_IN"] {
    let locale = Locale(identifier: id)
    let f = NumberFormatter()   // set up as formatAmount does
    f.locale = locale
    f.numberStyle = .decimal
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    let copied = f.string(from: 1_234_567.5) ?? ""
    check(Double(normalizeNumber(copied, locale: locale)) == 1_234_567.5, "\(id) reads back its own \(copied)")
}
check(evaluate("1’234’567.50") == 1_234_567.5, "a curly apostrophe is grouping")
check(evaluate("1'234'567.50") == 1_234_567.5, "a straight apostrophe is grouping")
check(evaluate("1'234") == 1234, "one apostrophe is grouping, never the decimal")
check(evaluate("1'234.5") == 1234.5, "one apostrophe with a decimal point")
check(evaluate("1’234,5") == 1234.5, "one apostrophe with a decimal comma")
check(normalizeNumber("1'234.567", locale: danish) == "1234.567", "a point after an apostrophe is decimal, even where . groups")
check(normalizeNumber("1'234,567", locale: american) == "1234.567", "a comma after an apostrophe is decimal, even where , groups")
check(evaluate("1'234.5*2+1’000") == 3469, "apostrophes inside an expression")
for typed in ["1'2'3", "1.2'345", "1,2'345", "1.234'567", "1'234.567'890", "1'234.5'678", "1'", "'500", "1''234", "0'123", "1234'567"] {
    check(evaluate(typed) == nil, "\(typed) is malformed")
    check(evaluate(typed.replacing("'", with: "’")) == nil, "\(typed) is malformed with curly apostrophes")
}
check(normalizeNumber("12,34,567", locale: indian) == "1234567", "lakh grouping")
check(normalizeNumber("1,23,45,678.50", locale: indian) == "12345678.50", "crore grouping with a decimal")
check(normalizeNumber("1,234,567", locale: indian) == "1234567", "Western grouping still reads on an Indian Mac")
check(normalizeNumber("12,34,567", locale: american) == "12,34,567", "lakh grouping is malformed where groups are threes")
for typed in ["123,45,678", "1,2,345", "12,34,56", "0,12,345"] {
    check(normalizeNumber(typed, locale: indian) == typed, "\(typed) is malformed on an Indian Mac too")
}
for typed in ["1,234,56,789", "12.34.567", "12'34'567"] {
    check(normalizeNumber(typed, locale: indian) == typed, "mixed or foreign two-digit groups are rejected: \(typed)")
}
check(evaluate("1'234.567,89") == nil && evaluate("1'234.567.890") == nil, "an apostrophe leaves . and , only the decimal role")

// convert
check(near(convert(100, from: "USD", to: "EUR", rates: ["USD": 1.08, "EUR": 1.0]), 92.5926),
      "cross rate through the base currency")
check(convert(5, from: "EUR", to: "EUR", rates: ["EUR": 1.0]) == 5, "same currency is identity")
check(convert(5, from: "XXX", to: "EUR", rates: ["EUR": 1.0]) == nil, "unknown currency")

// formatting
check(fractionDigits("USD") == 2, "USD has cents")
check(fractionDigits("DKK") == 2, "DKK has øre")
check(fractionDigits("VND") == 0, "VND has no minor unit")
check(fractionDigits("JPY") == 0, "JPY has no minor unit")
check(formatAmount(7076250, "VND").filter(\.isNumber) == "7076250", "no decimals on dong")
check(formatAmount(92.5926, "USD").filter(\.isNumber) == "9259", "cents are kept")
// The bug this replaced: a magnitude rule rounded anything over 1000 to whole units.
check(formatAmount(1234.56, "DKK").filter(\.isNumber) == "123456", "a large DKK amount keeps its øre")
check(formatAmount(1234, "USD").filter(\.isNumber) == "123400", "a round amount still shows cents")
check(formatAmount(7076250, "VND").count > 7, "big numbers are grouped")
check(formatReading(1.25, "JPY").filter(\.isNumber) == "125", "the hint keeps decimals a yen amount was typed with")
check(formatReading(1250, "JPY").filter(\.isNumber) == "1250", "a whole yen amount stays whole in the hint")
check(formatReading(12.5, "USD").filter(\.isNumber) == "1250", "the hint keeps the currency's own decimals")
check(shortDate("2026-10-28") == "28 Oct", "ECB date")
check(shortDate("nonsense") == "nonsense", "unparseable date passes through")

// the shape api.frankfurter.dev actually sends, and the cache round-trip
let payload = Data(#"{"amount":1.0,"base":"EUR","date":"2026-10-27","rates":{"USD":1.1619,"DKK":7.4742}}"#.utf8)
let decoded = try? JSONDecoder().decode(RateSet.self, from: payload)
check(decoded?.date == "2026-10-27", "decodes the API payload")
check(decoded?.rates["DKK"] == 7.4742, "decodes the rate table")
check(decoded?.fetchedAt == nil, "fetchedAt is absent from the API")
if var cached = decoded {
    cached.fetchedAt = Date(timeIntervalSince1970: 1)
    cached.vndDate = "2026-11-04"
    let round = (try? JSONEncoder().encode(cached)).flatMap {
        try? JSONDecoder().decode(RateSet.self, from: $0)
    }
    check(round == cached, "cache survives the round trip")
}
// a cache written before VND existed
let oldCache = Data(#"{"date":"2026-10-27","rates":{"USD":1.1619,"EUR":1.0},"fetchedAt":1}"#.utf8)
let old = try? JSONDecoder().decode(RateSet.self, from: oldCache)
check(old?.rates["USD"] == 1.1619, "an ECB-only cache still decodes")
check(old != nil && old?.vndDate == nil, "an ECB-only cache has no VND date")

// the shape currency-api actually sends, merged into the ECB table
let vndPayload = Data(#"{"date":"2026-11-04","eur":{"usd":1.1224,"vnd":28897.976603,"btc":0.0000105}}"#.utf8)
let quote = try? JSONDecoder().decode(VNDQuote.self, from: vndPayload)
check(quote?.date == "2026-11-04", "decodes the currency-api date")
check(quote?.eur.vnd == 28897.976603, "decodes the VND rate among the others")

let ecb = RateSet(date: "2026-11-03", rates: ["EUR": 1.0, "USD": 1.1619], fetchedAt: nil)
var merged = ecb
merged.addVND(quote, keeping: nil)
check(merged.rates["VND"] == 28897.976603, "VND joins the rate table")
check(merged.vndDate == "2026-11-04", "VND brings its own date")
check(merged.rates["USD"] == 1.1619 && merged.date == "2026-11-03", "ECB rates are untouched")
check(near(convert(100, from: "USD", to: "VND", rates: merged.rates), 2487131.130),
      "USD to VND crosses the merged table through EUR")

var stale = ecb
stale.rates["VND"] = 27000
stale.vndDate = "2026-11-01"
var refreshed = ecb
refreshed.addVND(quote, keeping: stale)
check(refreshed.rates["VND"] == 28897.976603 && refreshed.vndDate == "2026-11-04",
      "a fresh quote replaces the cached one")
var failed = ecb
failed.addVND(nil, keeping: stale)
check(failed.rates["VND"] == 27000 && failed.vndDate == "2026-11-01",
      "a failed VND fetch keeps the cached rate and date")
var none = ecb
none.addVND(nil, keeping: nil)
check(none.rates["VND"] == nil && none.vndDate == nil, "no quote and no cache means no VND")

// the row list the panel stores, and what @AppStorage falls back on
let rows = [Conversion(input: "1250+300*2", from: "DKK", to: "VND"), Conversion()]
check([Conversion](rawValue: rows.rawValue) == rows, "rows survive the round trip")
check([Conversion](rawValue: "[]") == nil, "an empty list is no list, so the default row is used")
check([Conversion](rawValue: "nonsense") == nil, "corrupt storage falls back to the default row")
check(Conversion().id != Conversion().id, "every row has its own identity")
// the exact shape JSONEncoder writes to UserDefaults today, so a format change shows up here
let stored = #"[{"id":"0B5C3E1A-7F4D-4C2B-9E8A-1D2F3A4B5C6D","input":"250","from":"DKK","to":"VND"}]"#
check([Conversion](rawValue: stored)?.first?.id.uuidString == "0B5C3E1A-7F4D-4C2B-9E8A-1D2F3A4B5C6D",
      "a list already on disk still decodes")
check([Conversion](rawValue: stored)?.first?.to == "VND", "a list already on disk keeps its pair")

// further targets on a row: `more` is on users' disks from now on, so lock its shape
let storedMore = #"[{"id":"0B5C3E1A-7F4D-4C2B-9E8A-1D2F3A4B5C6D","input":"250","from":"DKK","to":"VND","more":["USD","JPY"]}]"#
check([Conversion](rawValue: storedMore)?.first?.more == ["USD", "JPY"], "a stored row keeps its further targets, in order")
check([Conversion](rawValue: stored)?.count == 1 && [Conversion](rawValue: stored)?.first?.more == nil,
      "a row stored by 2.1, without `more`, still decodes")
let multi = [Conversion(from: "DKK", to: "VND", more: ["USD", "JPY"]), Conversion(more: []), Conversion()]
check([Conversion](rawValue: multi.rawValue) == multi, "further targets, none left and never added survive the round trip")
check(![Conversion()].rawValue.contains("more"), "a row with no further targets is stored as 2.1 stored it")
check(convert(5, from: "EUR", to: "BGN", rates: ["EUR": 1.0]) == nil, "a target missing from the table has no value")

check(Conversion(from: "DKK", to: "VND", more: ["USD"]).codes == ["DKK", "VND", "USD"] && Conversion().codes == ["USD", "EUR"],
      "a row's currencies are its pair, then its further targets")

// history: the last five conversions
let table = ["EUR": 1.0, "USD": 2.0, "DKK": 8.0]
func past(_ input: String, more: [String]? = nil) -> Past {
    Past(conversion: Conversion(input: input, from: "USD", to: "EUR", more: more), results: [])
}
func inputs(_ list: [Past]) -> [String] { list.map(\.conversion.input) }

let six = (1...6).reduce([Past]()) { remember(past("\($1)"), in: $0) }
check(inputs(six) == ["6", "5", "4", "3", "2"], "history keeps five, newest first")
check(inputs(remember(past("3"), in: six)) == ["3", "6", "5", "4", "2"], "a repeated conversion moves to the top")
check(remember(past("1", more: []), in: [past("1")]).count == 1 && remember(past("1"), in: [past("1", more: [])]).count == 1,
      "no `more` and an empty `more` are the same conversion")
check(remember(past("1", more: ["DKK"]), in: [past("1")]).count == 2, "a further target makes it a different conversion")
let reordered = remember(past("1", more: ["SEK", "DKK"]), in: [past("1", more: ["DKK", "SEK"])])
check(reordered.map(\.conversion.more) == [["SEK", "DKK"]], "the same currencies in another order are one entry, the newer one")
let swapped = Past(conversion: Conversion(input: "1", from: "USD", to: "DKK", more: ["EUR"]), results: [])
check(remember(swapped, in: [past("1", more: ["DKK"])]) == [swapped], "nor does it matter which target comes first")
check(remember(past("1", more: ["EUR"]), in: [past("1")]).count == 1,
      "a `more` code equal to `to` is not drawn, so it makes no difference")
for other in [Conversion(input: "1", from: "DKK", to: "EUR"), Conversion(input: "1", from: "USD", to: "DKK")] {
    check(remember(Past(conversion: other, results: []), in: [past("1")]).count == 2, "another pair is another entry")
}

let typed = Conversion(input: "100", from: "USD", to: "EUR", more: ["EUR", "DKK"])
let saved = Past(typed, rates: table)
check(saved?.conversion == typed, "the row is kept as typed")
check(saved?.results.map { $0.filter(\.isNumber) } == ["5000", "40000"]
      && saved?.results.map { String($0.suffix(3)) } == ["EUR", "DKK"],
      "results are To first, and a further target equal to To is omitted")
let gap = Past(Conversion(input: "100", from: "USD", to: "BGN", more: ["DKK"]), rates: table)
check(gap?.results.map { String($0.suffix(3)) } == ["DKK"], "a target without a rate is omitted")
check(Past(Conversion(to: "BGN"), rates: table) == nil, "no target with a rate is not saved")
check(Past(Conversion(input: "100+"), rates: table) == nil, "a half-typed row is not saved")
check(Past(Conversion(), rates: nil) == nil, "without rates nothing is saved")

let top = Conversion(input: "1"), untouched = Conversion(input: "2"), bottom = Conversion(input: "3")
let panel = [top, untouched, bottom]
check(remember(panel, edited: [], rates: table, in: []).isEmpty, "an unedited row is not saved")
check(inputs(remember(panel, edited: [top.id, bottom.id], rates: table, in: [])) == ["3", "1"],
      "only edited rows are saved, the lowest newest")
let kept = past("9")
check(remember(panel, edited: [top.id], rates: nil, in: [kept]) == [kept],
      "closing without rates leaves the history alone")
check(remember([Conversion(input: "7+")], edited: [top.id], rates: table, in: [kept]) == [kept],
      "an edit of a removed row changes nothing")

check(decodeHistory(Data()).isEmpty, "no stored history is an empty list")
check(decodeHistory(Data("nonsense".utf8)).isEmpty, "corrupt history is an empty list")
// the exact shape on users' disks, so a format change shows up here
let storedPast = Data(#"[{"conversion":{"id":"0B5C3E1A-7F4D-4C2B-9E8A-1D2F3A4B5C6D","input":"100","from":"USD","to":"EUR"},"results":["92.00 EUR"]}]"#.utf8)
let disk = decodeHistory(storedPast)
check(disk.first?.conversion.input == "100" && disk.first?.conversion.more == nil && disk.first?.results == ["92.00 EUR"],
      "a stored history still decodes, its results untouched")

// version comparison for the update notice
check(isNewer("v1.2", than: "1.1"), "a newer minor")
check(isNewer("v1.10", than: "1.9"), "ten is newer than nine, where a string compare disagrees")
check(isNewer("v2.0", than: "1.9.9"), "a newer major")
check(isNewer("v1.2.1", than: "1.2"), "a newer patch on a two-part version")
check(!isNewer("v1.1", than: "1.1"), "the same version is not newer")
check(!isNewer("v1.0", than: "1.1"), "an older version is not newer")
check(!isNewer("", than: "1.1"), "an empty tag is not newer")
check(!isNewer("nightly", than: "1.1"), "an unparseable tag is not newer")

check(!isNewer("v1.2.0", than: "1.2"), "a trailing zero is the same version")
check(isNewer("v1.2", than: "0"), "anything is newer than a build with no version")

let releasePayload = Data(#"{"tag_name":"v1.2","html_url":"https://example.com/r/v1.2","name":"x"}"#.utf8)
let release = try? JSONDecoder().decode(LatestRelease.self, from: releasePayload)
check(release?.tagName == "v1.2", "decodes the release tag")
check(release?.htmlUrl == "https://example.com/r/v1.2", "decodes the release page URL")

// signatureMatches: fails closed on anything it cannot vouch for
let ls = URL(fileURLWithPath: "/bin/ls"), cat = URL(fileURLWithPath: "/bin/cat")
let missing = URL(fileURLWithPath: "/nonexistent/CurrencyPop.app")
check(signatureMatches(candidate: ls, reference: ls), "a binary matches itself")
check(!signatureMatches(candidate: cat, reference: ls), "a different binary does not match")
check(!signatureMatches(candidate: missing, reference: ls), "a missing candidate does not match")
check(!signatureMatches(candidate: ls, reference: missing), "a missing reference does not match")

// replaceApp, offline: file:// URLs stand in for the download
func run(_ tool: String, _ args: String...) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    // A setup step that fails would let the refusal checks below pass for the wrong reason.
    guard (try? p.run()) != nil else { return check(false, "\(tool) launches") }
    p.waitUntilExit()
    if p.terminationStatus != 0 { check(false, "\(tool) \(args[0]) succeeds") }
}

/// A minimal ad-hoc signed bundle; the build number makes its signature unique.
func makeBundle(at app: URL, build: String) {
    let macOS = app.appendingPathComponent("Contents/MacOS")
    try? FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
    try? FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"),
                                      to: macOS.appendingPathComponent("CurrencyPop"))
    let plist: [String: String] = ["CFBundleIdentifier": "dev.local.currencypop",
                                   "CFBundleExecutable": "CurrencyPop", "CFBundleVersion": build,
                                   "CFBundleShortVersionString": "1.0"]
    try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Contents/Info.plist"))
    run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
}

func zipApp(_ app: URL, to archive: URL) {
    run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, archive.path)
}

func inode(_ url: URL) -> Int? {
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int
}

func installs(_ app: URL, from zip: URL, tag: String = "v1.0") async -> Bool {
    (try? await replaceApp(at: app, withZip: zip, tag: tag)) != nil
}

let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("currencypop-\(UUID())")
let installed = sandbox.appendingPathComponent("installed/CurrencyPop.app")
makeBundle(at: installed, build: "1")
check(signatureMatches(candidate: installed, reference: installed), "the test bundle is validly signed")
check(!hasTeamID(ls) && !hasTeamID(installed) && !hasTeamID(missing), "platform, ad-hoc and missing code have no team ID")
check(CommandLine.arguments.dropFirst().first.map { hasTeamID(URL(fileURLWithPath: $0)) } ?? false,
      "the Apple-signed compiler build.sh passes has a team ID")
let before = inode(installed)

let junk = sandbox.appendingPathComponent("junk.zip")
try? Data("not a zip".utf8).write(to: junk)
check(!(await installs(installed, from: junk)), "a download that is not a zip is refused")
check(inode(installed) == before, "a refused non-zip leaves the app alone")

check(!(await installs(installed, from: sandbox.appendingPathComponent("absent.zip"))),
      "a download that fails is refused")
check(inode(installed) == before, "a failed download leaves the app alone")

let other = sandbox.appendingPathComponent("other/CurrencyPop.app")
makeBundle(at: other, build: "2")
let otherZip = sandbox.appendingPathComponent("other.zip")
zipApp(other, to: otherZip)
check(!(await installs(installed, from: otherZip)), "a bundle signed by someone else is refused")
check(inode(installed) == before, "a refused signature leaves the app alone")

let renamed = sandbox.appendingPathComponent("renamed/Other.app")
try? FileManager.default.createDirectory(at: renamed.deletingLastPathComponent(), withIntermediateDirectories: true)
try? FileManager.default.copyItem(at: installed, to: renamed)
let renamedZip = sandbox.appendingPathComponent("renamed.zip")
zipApp(renamed, to: renamedZip)
check(!(await installs(installed, from: renamedZip)), "a zip without CurrencyPop.app inside is refused")
check(inode(installed) == before, "a zip without CurrencyPop.app leaves the app alone")

// Same signature, changed contents: only resource validation catches it.
let tampered = sandbox.appendingPathComponent("tampered/CurrencyPop.app")
let tamperedResources = tampered.appendingPathComponent("Contents/Resources")
try? FileManager.default.createDirectory(at: tampered.deletingLastPathComponent(), withIntermediateDirectories: true)
try? FileManager.default.copyItem(at: installed, to: tampered)
try? FileManager.default.createDirectory(at: tamperedResources, withIntermediateDirectories: true)
try? Data("added after signing".utf8).write(to: tamperedResources.appendingPathComponent("extra.txt"))
let tamperedZip = sandbox.appendingPathComponent("tampered.zip")
zipApp(tampered, to: tamperedZip)
check(!(await installs(installed, from: tamperedZip)), "a bundle changed after signing is refused")
check(inode(installed) == before, "a refused tampered bundle leaves the app alone")

// An ad-hoc requirement is the bundle's own hash, so only an identical copy passes.
let twinZip = sandbox.appendingPathComponent("twin.zip")
zipApp(installed, to: twinZip)
// The twin is 1.0: correctly signed, but older than the tag it was attached to.
check(!(await installs(installed, from: twinZip, tag: "v1.1")), "a bundle older than its tag is refused")
check(inode(installed) == before, "a refused downgrade leaves the app alone")
check(await installs(installed, from: twinZip, tag: "v0.9"), "a bundle newer than its tag installs")
check(await installs(installed, from: twinZip), "an identically signed bundle installs")
check(inode(installed) != before && signatureMatches(candidate: installed, reference: installed),
      "the app on disk is the new, still valid, bundle")
let copy = sandbox.appendingPathComponent("copy/CurrencyPop 2.app")
try? FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
try? FileManager.default.copyItem(at: installed, to: copy)
check(await installs(copy, from: twinZip) && signatureMatches(candidate: copy, reference: installed),
      "a renamed copy updates from CurrencyPop.app and keeps its name")
try? FileManager.default.removeItem(at: sandbox)

// A removed row's text field still reads and writes it while it ends editing.
var live = [Conversion(input: "1"), Conversion(input: "2")]
let gone = live.remove(at: 1)
check(live[keeping: gone].input == "2", "a removed row still reads its last value")
var late = gone
late.input = "3"
live[keeping: gone] = late
check(live.count == 1 && live[0].input == "1", "writing a removed row changes nothing")
var changed = live[0]
changed.input = "4"
live[keeping: live[0]] = changed
check(live[0].input == "4", "writing a row that is still there changes it")

print(failures == 0 ? "\nall checks passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)

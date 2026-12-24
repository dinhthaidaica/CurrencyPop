import SwiftUI
import AppKit

// MARK: - Model

let currentVersion = Bundle.main
    .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

/// Not from a bundle or a folder we cannot write to, which fails the swap; that
/// includes Gatekeeper's read-only translocated copy. Nor from a build with no
/// team ID, such as an ad-hoc build from source, whose signature no release can
/// match. There only the link works.
let canSelfUpdate = FileManager.default.isWritableFile(atPath: Bundle.main.bundlePath)
    && FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    && hasTeamID(Bundle.main.bundleURL)

/// The one accent in the panel, dark enough to read on white and light enough on black.
let accent = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 0.37, green: 0.83, blue: 0.72, alpha: 1)
        : NSColor(srgbRed: 0.05, green: 0.39, blue: 0.33, alpha: 1)
})

// MARK: - App

@main
struct CurrencyPopApp: App {
    var body: some Scene {
        MenuBarExtra("CurrencyPop", systemImage: "dollarsign.arrow.circlepath") {
            ConverterView()
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Panel

struct ConverterView: View {
    // Seeded from the keys the single-pair version wrote, so an upgrade opens
    // on the same pair. They are left in place; nothing reads them after this.
    @AppStorage("conversions") private var rows = [Conversion(
        input: UserDefaults.standard.string(forKey: "input") ?? "100",
        from: UserDefaults.standard.string(forKey: "from") ?? "USD",
        to: UserDefaults.standard.string(forKey: "to") ?? "EUR")]
    @AppStorage("cachedRates") private var cachedRates = ""
    @AppStorage("lastUpdateCheck") private var lastUpdateCheck = 0.0
    @AppStorage("latestTag") private var latestTag = ""
    @AppStorage("latestURL") private var latestURL = ""
    @AppStorage("history") private var history = Data()
    @AppStorage("showHistory") private var showHistory = true
    // Rows the user changed since the last close. Cleared there, so an old edit
    // is not saved again, and moved to the top, on every later close.
    @State private var edited: Set<UUID> = []
    @State private var installing = false
    @State private var failedTag = ""

    @State private var rates: RateSet?
    @State private var offline = false
    @FocusState private var focused: UUID?
    // ⌘S and ⇧⌘C stay here when focus leaves the fields; only the amount fields move it,
    // so tabbing onto another row's picker leaves them on the last row typed in.
    @State private var lastFocused: UUID?
    @State private var rowsHeight: CGFloat = 0

    var body: some View {
        // Past the smallest screen's height the rows scroll; the margin keeps the
        // bottom bar and the update notice on screen. Smallest, because
        // NSScreen.main follows the key window, which may be on another display.
        let cap = (NSScreen.screens.map(\.visibleFrame.height).min() ?? 800) - 140
        // The history column scrolls inside this height, so a new entry never
        // moves anything. The minimum fits about four entries beside one row.
        let height = max(min(rowsHeight, cap), showHistory ? min(240, cap) : 0)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            // Not $rows, which binds by position: see rows[keeping:].
                            ForEach(rows) { row in
                                // One view per id, so scrollTo lands on the row, not its divider.
                                VStack(alignment: .leading, spacing: 10) {
                                    if row.id != rows[0].id { Divider() }
                                    ConversionRow(
                                        conversion: tracked(row), rates: rates, focused: $focused,
                                        hasShortcuts: row.id == (rows.first { $0.id == lastFocused }?.id ?? rows[0].id),
                                        remove: rows.count > 1 ? { [id = row.id] in removeRow(id) } : nil,
                                        copiedRow: { save(rows[keeping: row]) })
                                }
                            }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
                    }
                    .frame(width: 312)
                    .onChange(of: rows.count) { old, new in
                        if new > old, let id = rows.last?.id { proxy.scrollTo(id, anchor: .bottom) }
                    }
                }
                if showHistory {
                    Divider()
                    ScrollView { recentList }.frame(width: 180)
                }
            }
            // A fixed height, not just a cap: the menu bar panel sizes itself from
            // the smallest height its content accepts, and a bare ScrollView
            // accepts zero, which hid every row.
            .frame(height: height)
            bottomBar
            if let update { updateNotice(update).padding(.top, 4) }
        }
        .padding(14)
        .frame(width: showHistory ? 545 : 340)   // 340, plus divider and column
        .tint(accent)
        .onChange(of: focused) { _, new in if let new { lastFocused = new } }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = rows[0].id }
        }
        .onDisappear(perform: saveEdited)
        // Quitting does not fire onDisappear, so this covers ⌘Q, logout and relaunch.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in saveEdited() }
        .task { await loadRates() }
        .task { await checkForUpdate() }    // its own task, so a slow rate fetch does not hold it up
    }

    // MARK: Rows

    private var bottomBar: some View {
        HStack {
            Button(action: addRow) {
                Label("Add conversion", systemImage: "plus")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("n", modifiers: .command)
            .help("Add a conversion (⌘N)")
            Text("v\(currentVersion)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize()    // a long footer shrinks instead
                .accessibilityLabel("Version \(currentVersion)")
            Spacer()
            Button { showHistory.toggle() } label: {
                Label(showHistory ? "Hide recent" : "Show recent", systemImage: "sidebar.right")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(showHistory ? accent : Color.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(showHistory ? "Hide recent conversions" : "Show recent conversions")
            Text(footer)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .help("ECB rates via frankfurter.dev; VND from fawazahmed0's currency-api")
        }
    }

    /// Once for the whole panel: every row converts with the same table.
    private var footer: String {
        guard let rates else { return "" }
        let source: String
        if let vndDate = rates.vndDate, rows.contains(where: { $0.codes.contains("VND") }) {
            // Kept short; the tooltip names the source.
            source = "ECB \(shortDate(rates.date)) · VND \(shortDate(vndDate))"
        } else {
            source = "ECB rate \(shortDate(rates.date))"
        }
        return source + (offline ? " · offline" : "")
    }

    /// A new row starts on the last row's currencies, the likeliest ones to want again.
    private func addRow() {
        let last = rows[rows.count - 1]
        append(Conversion(from: last.from, to: last.to, more: last.more))
    }

    private func append(_ new: Conversion) {
        rows.append(new)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = new.id }
    }

    /// Focus moves only if it was on the removed row: to the row that takes its
    /// place, or the one above when it was the last. A turn later, because
    /// moving it in the same update breaks.
    private func removeRow(_ id: UUID) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        rows.remove(at: i)
        if focused == id { DispatchQueue.main.async { focused = rows[min(i, rows.count - 1)].id } }
    }

    // MARK: History

    /// Marks a row as the user's own edit. The app's changes (the USD/EUR reset)
    /// write to `rows` directly and so are not counted.
    private func tracked(_ row: Conversion) -> Binding<Conversion> {
        Binding(get: { rows[keeping: row] }, set: {
            if $0 != rows[keeping: row] { edited.insert($0.id) }
            rows[keeping: row] = $0
        })
    }

    private func save(_ row: Conversion) {
        if let past = Past(row, rates: rates?.rates) { store(remember(past, in: decodeHistory(history))) }
    }

    private func saveEdited() {
        store(remember(rows, edited: edited, rates: rates?.rates, in: decodeHistory(history)))
        edited = []
    }

    private func store(_ list: [Past]) {
        if let data = try? JSONEncoder().encode(list) { history = data }
    }

    private var recentList: some View {
        let entries = Array(decodeHistory(history).enumerated())
        return VStack(alignment: .leading, spacing: 4) {
            Text("RECENT")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .kerning(1.2)
                .foregroundStyle(.secondary)
            if entries.isEmpty {
                Text("Nothing yet. Copy a result to keep it.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(entries, id: \.offset) { entry in
                        if entry.offset > 0 { Divider() }
                        recentEntry(entry.element)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Always a new row, with its own id: nothing on screen is overwritten.
    private func recentEntry(_ past: Past) -> some View {
        let old = past.conversion
        let amount = "\(old.input) \(old.from)"
        return Button {
            append(Conversion(input: old.input, from: old.from, to: old.to, more: old.more))
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(amount)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)   // keeps the currency code
                Text(past.results.joined(separator: "\n"))   // one per line, the column is narrow
                    .foregroundStyle(accent)
            }
            .font(.system(size: 11, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add again: \(amount) to \(past.results.joined(separator: ", "))")
        .help("Add this conversion again")
    }

    // MARK: Updates

    /// Read from what the last check stored, so the notice is on screen the
    /// instant the panel opens rather than a second later. It disappears by
    /// itself once the running version catches up with the tag.
    private var update: (tag: String, url: URL)? {
        guard isNewer(latestTag, than: currentVersion),
              let url = URL(string: latestURL) else { return nil }
        return (latestTag, url)
    }

    /// Offers the install only where it can work; a release that failed to install
    /// falls back to the download link for the rest of this run, a newer one does not.
    /// As the link, the whole pill is clickable; as the install, only the button.
    @ViewBuilder
    private func updateNotice(_ update: (tag: String, url: URL)) -> some View {
        let installable = canSelfUpdate && failedTag != update.tag
        let pill = HStack(spacing: 5) {
            Image(systemName: "arrow.down.circle")
            Text(installing ? "Installing \(update.tag)…"
                 : failedTag == update.tag ? "Couldn't install \(update.tag)" : "\(update.tag) available")
            Spacer(minLength: 0)
            if installable {
                Button { Task { await install(tag: update.tag) } } label: { Text("Install & relaunch").underline() }
                    .disabled(installing)
            } else {
                Text("Download").underline()
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(accent)
        .padding(.vertical, 6)
        .padding(.horizontal, 9)
        .background(RoundedRectangle(cornerRadius: 7).fill(accent.opacity(0.12)))
        if installable { pill } else { Link(destination: update.url) { pill }.buttonStyle(.plain) }
    }

    /// The zip of `tag` itself, not releases/latest, so what installs is the version the notice names.
    private func install(tag: String) async {
        guard !installing else { return }   // .disabled lands a render late; a double-click gets here twice
        installing = true
        // release.sh uploads it under this name; a release without it fails once and falls back to the link
        let zip = URL(string: "https://github.com/dinhthaidaica/CurrencyPop/releases/download")!
            .appending(path: tag).appending(path: "CurrencyPop.zip")   // escapes a # or ? in the tag
        do {
            try await replaceApp(at: Bundle.main.bundleURL, withZip: zip, tag: tag)
            relaunch()
        } catch {
            NSLog("CurrencyPop update failed: %@", "\(error)")
            installing = false
            failedTag = tag
        }
    }

    /// Opens the new bundle once this process is gone; while it still runs,
    /// `open` would only bring the old one forward.
    private func relaunch() {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.1; done; /usr/bin/open "$0""#,
                           Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)]
        // No helper, no relaunch: stay open, and offer the button again rather than a stuck "Installing…".
        guard (try? shell.run()) != nil else { installing = false; return }
        NSApp.terminate(nil)
    }

    private func checkForUpdate() async {
        guard Date.now.timeIntervalSince1970 - lastUpdateCheck > 86_400 else { return }
        let url = URL(string: "https://api.github.com/repos/dinhthaidaica/CurrencyPop/releases/latest")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let release = try? JSONDecoder().decode(LatestRelease.self, from: data) else {
            if Task.isCancelled { return }      // the panel closed mid-request: not a failure
            // Retry in an hour: not a day, which would go quiet on one blip, and
            // not every open, which spends GitHub's unauthenticated rate limit.
            lastUpdateCheck = Date.now.timeIntervalSince1970 - 86_400 + 3_600
            return
        }
        lastUpdateCheck = Date.now.timeIntervalSince1970
        latestTag = release.tagName
        latestURL = release.htmlUrl
    }

    // MARK: Rates

    private func loadRates() async {
        let cached = decodeCache()
        if let cached { rates = cached }                       // show something immediately
        // ponytail: the VND check only bites until currency-api has answered once;
        // after that a cache with VND in it waits out the hour like any other.
        // If it never answers, every open refetches both; the cache still shows first.
        if let at = cached?.fetchedAt, Date.now.timeIntervalSince(at) < 3600,
           cached?.rates["VND"] != nil { return }

        do {
            async let vnd = fetchVND()
            let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=EUR")!
            let (data, _) = try await URLSession.shared.data(from: url)
            var fresh = try JSONDecoder().decode(RateSet.self, from: data)
            fresh.rates["EUR"] = 1.0                           // the base is not in the payload
            fresh.addVND(await vnd, keeping: cached)
            fresh.fetchedAt = .now
            rates = fresh
            // A currency can leave the ECB list between launches.
            for i in rows.indices {
                if fresh.rates[rows[i].from] == nil { rows[i].from = "USD" }
                if fresh.rates[rows[i].to] == nil { rows[i].to = "EUR" }
            }
            offline = false
            if let encoded = try? JSONEncoder().encode(fresh) {
                cachedRates = String(decoding: encoded, as: UTF8.self)
            }
        } catch {
            offline = rates != nil                             // stale rates still convert
        }
    }

    /// The one rate the ECB table lacks. nil on any failure; the merge then keeps the cached one.
    private func fetchVND() async -> VNDQuote? {
        let url = URL(string: "https://latest.currency-api.pages.dev/v1/currencies/eur.json")!
        // 5s idle, not the default 60: the ECB rates wait on this before they reach the screen.
        guard let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5))
        else { return nil }
        return try? JSONDecoder().decode(VNDQuote.self, from: data)
    }

    private func decodeCache() -> RateSet? {
        guard !cachedRates.isEmpty else { return nil }
        return try? JSONDecoder().decode(RateSet.self, from: Data(cachedRates.utf8))
    }
}

// MARK: - Row

/// One conversion: amount, pair, result. The panel stacks as many as you add.
struct ConversionRow: View {
    @Binding var conversion: Conversion
    let rates: RateSet?
    var focused: FocusState<UUID?>.Binding
    let hasShortcuts: Bool                   // one row at a time, not every row at once
    let remove: (() -> Void)?                // nil for the only row, so it has no ×
    let copiedRow: () -> Void                // an amount of this row went to the clipboard

    @State private var lastAmount: Double?  // last good amount, kept while you retype
    @State private var swapAngle = 0.0
    @State private var copied: String?      // the currency just copied

    /// nil while the expression is half-typed.
    private var amount: Double? { evaluate(conversion.input) }

    private var result: Double? { converted(amount, to: conversion.to) }

    /// What is on screen: stale while the field is half-typed.
    private var displayed: Double? { converted(lastAmount, to: conversion.to) }

    private func converted(_ amount: Double?, to code: String) -> Double? {
        guard let amount, let rates else { return nil }
        return convert(amount, from: conversion.from, to: code, rates: rates.rates)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            amountLabel
            amountField
            pickerRow
            resultBlock
            extraSection   // outside resultBlock, whose tap copies the primary amount
            addCurrencyButton
        }
        .onChange(of: amount) { _, new in if let new { lastAmount = new } }
        .onAppear { lastAmount = amount }
    }

    // MARK: Amount

    private var amountLabel: some View {
        HStack {
            Text("AMOUNT")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .kerning(1.2)
                .foregroundStyle(.secondary)
            Spacer()
            if let subtotal {
                Text("= " + subtotal)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(accent)
                    // Dimmed, not gone: a half-typed expression should not make the
                    // panel twitch on every keystroke.
                    .opacity(amount == nil ? 0.35 : 1)
            }
            if let remove {
                Button(action: remove) {
                    Label("Remove conversion", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(conversion.from) to \(conversion.to)")
                .help("Remove this conversion")
            }
        }
    }

    /// The running total, shown when the field holds more than a plain number:
    /// an operator, or a "." or "," whose reading ("1.250" as 1250 or 1.25)
    /// should be visible rather than guessed silently.
    @State private var lastSubtotal: String?
    private var subtotal: String? {
        guard conversion.input.contains(where: { "+-*/.,".contains($0) }) else { return nil }
        guard let amount else { return lastSubtotal }
        return formatReading(amount, conversion.from)
    }

    private var amountField: some View {
        HStack(spacing: 8) {
            TextField("", text: $conversion.input)
                .textFieldStyle(.plain)
                .font(.system(size: 24, design: .monospaced))
                .focused(focused, equals: conversion.id)
                .onChange(of: conversion.input) { _, _ in lastSubtotal = subtotal }
            Text(conversion.from)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
    }

    // MARK: Currencies

    private var pickerRow: some View {
        HStack(spacing: 10) {
            VStack(spacing: 6) {
                picker("From", $conversion.from)
                picker("To", $conversion.to)
            }
            Button(action: swap) {
                Label("Swap currencies", systemImage: "arrow.up.arrow.down")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(accent.opacity(0.14)))
                    .rotationEffect(.degrees(swapAngle))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(hasShortcuts ? KeyboardShortcut("s", modifiers: .command) : nil)
            .help("Swap currencies (⌘S)")
        }
    }

    /// Whatever today's rate table actually holds; the static list only covers
    /// the moments before the first fetch answers.
    private var available: [String] {
        rates.map { $0.rates.keys.sorted() } ?? fallbackCurrencies
    }

    private func picker(_ title: String, _ selection: Binding<String>,
                        excluding: [String] = [], named: Bool = true) -> some View {
        // The selection is listed even when the table lacks it, or the picker renders blank.
        let current = selection.wrappedValue
        var codes = available.filter { !excluding.contains($0) }
        if !codes.contains(current) { codes = (codes + [current]).sorted() }
        return Picker(title, selection: selection) {
            ForEach(codes, id: \.self) { code in
                Text(named ? "\(code)   \(currencyName(code))" : code).tag(code)
            }
        }
        .labelsHidden()
    }

    private func swap() {
        (conversion.from, conversion.to) = (conversion.to, conversion.from)
        withAnimation(.easeInOut(duration: 0.25)) { swapAngle += 180 }
    }

    // MARK: Result

    private var resultBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(copied == conversion.to ? "COPIED" : "CONVERTS TO")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .kerning(1.2)
                .foregroundStyle(copied == conversion.to ? accent : Color.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(displayed.map { formatAmount($0, conversion.to) } ?? "—")
                    .font(.system(size: 32, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    // Nothing shares this line but the currency code, so eleven
                    // digits of rupiah fit before the scale factor has to bite.
                    .minimumScaleFactor(0.5)
                    // The last good result is kept while you retype, but dimmed:
                    // full strength it read as the answer for what the field holds
                    // (176 DKK shown as if it were 176,12 DKK).
                    .opacity(result == nil ? 0.35 : 1)
                    .accessibilityValue(result == nil && displayed != nil ? "out of date" : "")
                Text(conversion.to)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(footnote)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                copyButton(conversion.to)
                    // ⌘C stays with the field
                    .keyboardShortcut(hasShortcuts ? KeyboardShortcut("c", modifiers: [.command, .shift]) : nil)
                    .help("Copy the converted amount (⇧⌘C)")
            }
            .padding(.top, 2)
        }
        .contentShape(Rectangle())
        .onTapGesture { copy(conversion.to) }
    }

    private func copyButton(_ code: String) -> some View {
        Button { copy(code) } label: {
            // Text(Image:) rather than Image: the symbol then carries a text
            // baseline, so it lines up with the result instead of the row's bottom.
            Text(Image(systemName: copied == code ? "checkmark" : "doc.on.doc"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(copied == code ? accent : Color.secondary)
                .frame(width: 16, height: 16)   // the two symbols differ in size; the line must not move
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(converted(amount, to: code) == nil)
        .accessibilityLabel("Copy \(code) amount")
    }

    /// The ECB date, the VND date and the offline mark sit once in the panel's bottom bar.
    private var footnote: String {
        guard let rates else { return "fetching rates…" }
        // A recent entry can bring back a currency the table has since lost.
        guard let unit = convert(1, from: conversion.from, to: conversion.to,
                                 rates: rates.rates) else { return "no rate" }
        return "1 \(conversion.from) = \(formatRate(unit)) \(conversion.to)"
    }

    private func copy(_ code: String) {
        guard let value = converted(amount, to: code) else { return }   // never the stale, dimmed value
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(formatAmount(value, code), forType: .string)
        copiedRow()
        withAnimation { copied = code }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            // A newer copy of another currency keeps its own checkmark.
            if copied == code { withAnimation { copied = nil } }
        }
    }

    // MARK: Extra targets

    @ViewBuilder
    private var extraSection: some View {
        // Keyed by offset, so two lines can never share an id. A line matching To
        // is hidden, not removed: it is back once To moves on.
        let lines = Array((conversion.more ?? []).enumerated()).filter { $0.element != conversion.to }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("ALSO CONVERTS TO")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .kerning(1.2)
                    .foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(lines, id: \.offset) { line in
                        if line.offset != lines.first?.offset { Divider() }
                        extraLine(line.offset, line.element)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            }
        }
    }

    private func extraLine(_ i: Int, _ code: String) -> some View {
        // Bounds-checked: SwiftUI can still read a line's binding after it is removed.
        let selection = Binding(
            get: { conversion.more.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? code },
            set: { if conversion.more?.indices.contains(i) == true { conversion.more?[i] = $0 } })
        return HStack(spacing: 6) {
            picker("Also convert to", selection,
                   excluding: conversion.codes, named: false)   // the picker re-adds its own
                .fixedSize()
            Spacer(minLength: 0)   // amounts line up on the right, easy to compare
            Text(converted(lastAmount, to: code).map { formatAmount($0, code) } ?? "—")
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity(converted(amount, to: code) == nil ? 0.35 : 1)
                .accessibilityValue(converted(amount, to: code) == nil && converted(lastAmount, to: code) != nil
                                    ? "out of date" : "")
            copyButton(code)
            Button {
                if conversion.more?.indices.contains(i) == true { conversion.more?.remove(at: i) }
            } label: {
                Label("Remove \(code)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Remove this currency")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { copy(code) }
    }

    /// Adds the first currency the row does not show yet; gone when there is none.
    @ViewBuilder
    private var addCurrencyButton: some View {
        if let next = available.first(where: { !conversion.codes.contains($0) }) {
            Button { conversion.more = (conversion.more ?? []) + [next] } label: {
                Label("Add currency", systemImage: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

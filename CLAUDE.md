# CurrencyPop — handbook for agents

Everything an agent needs to pick this repository up cold. `README.md` is the
user-facing description; this file is the working knowledge behind it. Where
this file, the README and `docs/plan.html` disagree, the code wins, then this
file, then the README, then `docs/plan.html`.

## What it is

A macOS menu bar app (circled `$` icon, no Dock icon, no window) that converts an
amount or a flat arithmetic expression (`1250+300*2`) between currencies. The panel is
a stack of independent conversion rows. Rates come from the ECB via
frankfurter.dev, plus VND from currency-api. The app checks GitHub once a day
for a newer release and can install it in place.

- Repo: `github.com/dinhthaidaica/CurrencyPop`, default branch `main`, linear history.
- Releases: `gh release list` is the authority. `build.sh` on `main` holds the
  last released version, or the next one between the owner's release commit
  and a successful `./release.sh`.
- Bundle ID `dev.local.currencypop`, macOS 14+, universal (arm64 + x86_64).
- No dependencies, no Xcode project, no Swift package. Two Swift source files.

## Commands

```sh
./build.sh        # compile both arches with swiftc, lipo, assemble CurrencyPop.app, ad-hoc sign
./build.sh run    # build, kill any running copy, open the app (look for the circled $ in the menu bar)
./build.sh test   # compile Math.swift + tests/main.swift into .build/selftest and run it
./release.sh vX.Y # owner only (see Releasing): test, build, sign, notarise, staple, gh release create
swift tools/makeicon.swift   # from the repo root: rewrites ./CurrencyPop.icns (only when the mark changes)
```

Needs only the Xcode command line tools. `./build.sh test` must print
`all checks passed` and exit 0, but it never compiles `CurrencyPop.swift`, so a
renamed or re-typed function in `Math.swift` can pass the tests and still break
the app. Also run plain `./build.sh` before calling any change done. There is
no CI. The test run passes the path of `swiftc` to the test binary because one
check needs an Apple-signed binary with a team ID.

`.build/` and `CurrencyPop.app/` are build output and git-ignored.

## Files

| File | Role |
| --- | --- |
| `Math.swift` | Everything testable, Foundation + Security only, no UI: the rate and row models (with the `@AppStorage` JSON conformance), parsing, conversion, formatting, version comparison, signature checks and `replaceApp`. |
| `CurrencyPop.swift` | SwiftUI + AppKit: `CurrencyPopApp` (`MenuBarExtra`, `.window` style), `ConverterView` (the panel: rows, bottom bar, footer, update notice, rate loading, update check, install, relaunch), `ConversionRow` (one row). Globals `currentVersion`, `canSelfUpdate`, `accent`. |
| `tests/main.swift` | Plain `check(bool, label)` assertions over `Math.swift`, including offline installer tests against throwaway ad-hoc-signed bundles in a temp dir. |
| `build.sh` | The build. Holds the **Info.plist**, including `CFBundleShortVersionString` / `CFBundleVersion`, and the minimum OS. |
| `release.sh` | The release. One-time setup (certificate, notarytool profile) is documented at its top. |
| `notes/vX.Y.md` | Hand-written release notes; `release.sh` uses `notes/<tag>.md` if present. |
| `tools/makeicon.swift` | Draws the icon. The `.icns` is committed. |
| `docs/plan.html` | Original design plan, written before the code (its "New Xcode project" step was never followed), and the "deliberately left out" list with triggers. Treat everything else in it (snippets, mockup, type and accent rules) as history; the code wins. |

## How it works

### Panel and rows (`ConverterView`, `ConversionRow`)

- `rows: [Conversion]` lives in `@AppStorage("conversions")` as one JSON string
  (via the `Array: RawRepresentable` extension in `Math.swift`). Each
  `Conversion` is `{id: UUID, input: String, from: String, to: String,
  more: [String]?}`; `input` is kept exactly as typed, `more` holds the
  further targets below the pair.
- Default row is seeded from the v1 single-pair keys `input`/`from`/`to`
  (falling back to `100`, `USD`, `EUR`), so v1 users upgrade onto their pair.
  Those old keys are never written or deleted.
- `+` / ⌘N adds a row copying the last row's pair and `more`, and focuses it; `×` removes a
  row (hidden when only one is left). Focus moves on a later run-loop turn
  because moving it in the same update breaks.
- ⌘S (swap) and ⇧⌘C (copy) are attached to exactly one row: the last row whose
  amount field had focus (`lastFocused`), else the first.
- The row stack is a `ScrollView`. The `HStack` around it and the recent
  column has an explicit **height**: `max(min(content height, cap),
  showHistory ? min(240, cap) : 0)`, with cap = smallest screen
  visibleFrame height − 140. A bare ScrollView in a `MenuBarExtra` window
  collapses to zero height; don't remove the frame.
- The bottom bar shows `v` + `currentVersion` next to **Add conversion**; a long
  rate footer shrinks, the version does not.
- One accent color (`accent`, teal, light/dark variants).

### Recent conversions

- `Past` and `remember` live in `Math.swift`. The same input and drawn
  currencies replace the older entry, whatever order the targets are in.
- Saved on copy (that row), on panel close and on app termination (only rows
  the user edited since the last
  close or quit). Half-typed rows and rows with no
  rates are skipped.
- Shown in a 180 pt column beside the rows (`showHistory`). The column
  scrolls inside the rows' height, so a copy never resizes the panel.
- A click appends a row with a new id; nothing on screen is overwritten.

### Amount field: parse, evaluate, display

`evaluate(input)` pipeline, in `Math.swift`:

1. Strip whitespace.
2. Each run of non-operator characters goes through `normalizeNumber`, which
   resolves `.`, `,` and apostrophes: `’` or `'` → always grouping, and a `.`
   or `,` beside it is the decimal; both `.` and `,` → the last is the decimal;
   one mark repeated → grouping; one mark once after 1–3 digits (not a leading
   `0`) and before exactly 3 digits (`1.250`) → the **locale's** grouping
   separator decides; anything else → decimal. Groups are threes; `12,34,567`
   also reads where the locale groups that way (`secondaryGroupingSize` 2, its
   own separator only). Malformed grouping stays malformed, so the regex
   rejects it.
3. Regex gate `^[0-9]+(\.[0-9]+)?([-+*/][0-9]+(\.[0-9]+)?)*$`. **This regex is
   the crash guard**: `NSExpression` raises an Objective-C exception on bad
   syntax that Swift cannot catch, and a field mid-typing is malformed most of
   the time. Never let anything else reach `NSExpression`.
4. Every integer literal gets `.0` appended, because NSExpression does integer
   division on integers (`100/3` → 33).
5. Non-finite results (`1/0`) → nil.

`nil` means "half-typed". The row keeps the last good amount (`lastAmount`),
derives every target's result from it, and shows those **dimmed** with VoiceOver value "out of date", and copy is
disabled and refuses it. The `= …` hint above the field shows once the input
contains an operator, `.` or `,` (so the separator reading is visible; an
apostrophe has only one reading and doesn't trigger it) and has
parsed since; while it doesn't parse, the last reading stays, dimmed. So `100+`
shows no hint until `100+5`.

Out of scope on purpose: parentheses, `%`, unary minus (each would widen the
regex and reopen the crash).

### Conversion and formatting

- `convert` crosses through EUR, the base of the rate table, so any pair works.
- `formatAmount` uses the currency's minor unit from `NumberFormatter`, never
  the size of the number. `formatReading` (the hint) allows up to 2 decimals so
  that `1,25 JPY` doesn't read as `1`.
- The picker lists the keys of the current rate table (the cache, then the
  fetch), plus its own selection if the table lacks it. `fallbackCurrencies`
  is used only when there is no cache yet.

### Rates (`loadRates`, `fetchVND`, `RateSet.addVND`)

Runs on every panel open (`.task`):

1. Decode `cachedRates` and show it immediately.
2. If the cache is < 1 hour old **and** contains VND, stop.
3. Otherwise fetch ECB (`api.frankfurter.dev/v1/latest?base=EUR`) and VND
   (`latest.currency-api.pages.dev/v1/currencies/eur.json`, 5 s timeout) in
   parallel. Add `EUR: 1.0` (not in the payload). `addVND` merges the VND rate
   and its own date; on VND failure it keeps the cached VND rate and date.
4. Any row whose currency vanished from the table resets to USD / EUR (the ECB
   does drop currencies, e.g. BGN). VND vanishes too when currency-api fails
   and the cache holds no VND rate. A code in `more` is not reset: it stays
   and shows "—". A code in `more` equal to `to` is kept but not drawn.
5. Save to `cachedRates`. On ECB failure with a cache on screen, footer shows
   `· offline`; stale rates keep converting.

Footer: `ECB rate 28 Oct`, or `ECB 28 Oct · VND 4 Nov` when any row uses VND.
Known ceiling (`ponytail:` comment in code): if currency-api never answers,
every open refetches both sources.

### Update check and in-app install

- `checkForUpdate` (its own `.task`, so a slow rate fetch doesn't block it):
  at most once per 86 400 s, GET
  `api.github.com/repos/dinhthaidaica/CurrencyPop/releases/latest`, store
  `latestTag` / `latestURL`. On failure retry after 1 hour (sets
  `lastUpdateCheck` back by 23 h). Cancellation (panel closed) is not a failure.
- The notice shows when `isNewer(latestTag, than: currentVersion)` — numeric,
  component-wise, leading `v` ignored, unparseable → not newer.
- **Install & relaunch** shows only when `canSelfUpdate`: bundle and its parent
  folder writable (excludes Gatekeeper translocation) **and** the running app
  has a team ID (excludes ad-hoc builds from source). Otherwise, or after a
  failed install of that tag, the whole pill is a Download link.
- `replaceApp(at:withZip:tag:)`: download
  `…/releases/download/<tag>/CurrencyPop.zip` into an
  `itemReplacementDirectory` on the app's volume, `ditto -x -k`, take
  `CurrencyPop.app` from it, require `signatureMatches(candidate:, reference:
  running app)` (designated requirement = same bundle ID + same team; strict,
  all arches, nested code), require its version ≥ the tag, then
  `replaceItemAt`. Every failure throws before the installed bundle is touched.
- `relaunch()` spawns `/bin/sh` that waits for this PID to exit, then
  `open`s the bundle path, and terminates. If the helper can't start, the
  button comes back.
- Failures are logged with `NSLog("CurrencyPop update failed: …")`.

**Coupled across files — change together or installs break:** the bundle ID in
`build.sh`, the Developer ID team, the asset name `CurrencyPop.zip` containing
`CurrencyPop.app` at its root (`release.sh`), the repo path in both URLs in
`CurrencyPop.swift`, and the tag matching `CFBundleShortVersionString`
(`release.sh` enforces it; a tag ahead of the bundle would offer itself forever).
The bundle ID is also the UserDefaults domain: changing it drops every user's
saved rows and rate cache.

## Persisted state

All in `UserDefaults`, domain `dev.local.currencypop`.

| Key | Type | Written by | Meaning |
| --- | --- | --- | --- |
| `conversions` | JSON string | row edits, `loadRates`' USD/EUR reset | `[Conversion]`. Empty or corrupt decodes to nil, so the default row is used. |
| `showHistory` | Bool, default true | the sidebar button | Whether the recent column is open. |
| `history` | JSON data | copy, panel close, app quit | `[Past]`: a `Conversion` plus its result strings, newest first, five at most. Corrupt decodes to empty. Never written per keystroke. |
| `cachedRates` | JSON string | `loadRates` | `RateSet` incl. `fetchedAt`, `vndDate`. |
| `lastUpdateCheck` | Double (epoch s) | `checkForUpdate` | Throttle for the GitHub call. |
| `latestTag`, `latestURL` | String | `checkForUpdate` | Last seen release. |
| `input`, `from`, `to` | String | v1.x only | Seed the default row whenever `conversions` is absent, empty or corrupt (the default is never stored). |

Debugging:

```sh
defaults read dev.local.currencypop
defaults write dev.local.currencypop lastUpdateCheck -float 0   # force an update check on next open
defaults delete dev.local.currencypop cachedRates                # force a rate fetch; VND rows reset to USD/EUR if currency-api fails on it
log stream --predicate 'process == "CurrencyPop"'               # watch for the NSLog from a failed install
log show --last 1h --predicate 'process == "CurrencyPop"'       # find one that already happened
# show the update notice on a dev build (Download link only, since ad-hoc builds have no team ID);
# the last line holds off the daily check, which would otherwise replace the fake tag on the same open
defaults write dev.local.currencypop latestTag v9.9
defaults write dev.local.currencypop latestURL https://github.com/dinhthaidaica/CurrencyPop/releases/latest
defaults write dev.local.currencypop lastUpdateCheck -float "$(date +%s)"
```

The fake `v9.9` lands in the defaults an installed release shares, so a
Developer ID copy shows **Install & relaunch** for it too. Clicking it fails
safely (there is no such download), but the notice stays until the next daily
check, a day later, replaces the tag. To undo it at once, even offline, run
`defaults delete dev.local.currencypop latestTag`: an empty tag is never newer,
and the next daily check stores the real one.

Network traffic is exactly: frankfurter.dev, currency-api, api.github.com
(daily), and the release zip on Install. Keep it that way; the README promises it.

## Invariants that are easy to break

- Nothing but a regex-approved string reaches `NSExpression`.
- `Conversion` is `public` only because the `Array: RawRepresentable`
  retroactive conformance must be public. Its JSON shape is on users' disks; a
  test decodes a literal stored string, so a format change fails loudly.
  Make new fields `Optional`. A non-optional `var` with a default value is
  still a required key for the synthesized decoder, so old JSON fails to
  decode and every user's rows silently fall back to the default row.
- The regex gate uses `[0-9]`, never `\d`: `\d` admits non-ASCII digits
  (`1,٢٣٤`) that crash NSExpression. `docs/plan.html` still shows the old `\d`
  version; don't copy it. The `1,٢٣٤` check in `tests/main.swift` guards it.
- `init?(rawValue:)` returns nil for `[]` so the panel never opens empty.
- A stale result is dimmed and never copied.
- Precision follows the currency, never the magnitude.
- The `HStack` holding the row ScrollView keeps its explicit height.
- Installer fails closed: any doubt → throw before `replaceItemAt`. Read the
  new Info.plist with `NSDictionary(contentsOf:)`, not `Bundle(url:)` (cached by path).
- Minimum macOS 14 (`MenuBarExtra` needs 13, two-parameter `onChange` needs 14);
  it is set in `build.sh` in two places (`MIN` and `LSMinimumSystemVersion`).
- `LSUIElement` true: no Dock icon. Don't add windows or a settings scene casually.

## Making changes

1. Branch from `main` (`feature/…` or `fix/…`, a name that `git branch -a`
   doesn't show). Don't commit to `main` (release commits are the one
   exception).
2. Put logic in `Math.swift`, add `check(...)` lines to `tests/main.swift`
   (comparisons on formatted strings use `.filter(\.isNumber)` so they pass in
   any locale), then run `./build.sh test && ./build.sh`.
3. For UI changes, `./build.sh run` and click the circled `$`. An ad-hoc dev build never
   shows **Install & relaunch** (no team ID); test the installer through the tests.
   A dev build shares the `dev.local.currencypop` defaults with any installed
   release, so it edits your real rows, and `./build.sh run` (`pkill -x
   CurrencyPop`) also quits the installed copy.
4. Update `README.md`, this file, and `docs/plan.html` if a design decision
   changes, in the same PR, as earlier PRs did.
5. Open a PR; it is merged with a linear history. Sync with `main` by
   rebasing, not merging.

Nothing from the README's "Deliberately left out" list goes in before its
trigger in `docs/plan.html` fires.

Commit messages: the subject is one plain imperative sentence about the effect
(e.g. "Dim a stale result and never copy it"). The body is a short paragraph,
wrapped at 72 columns, on what was wrong before and why this change fixes it.
No `feat:`-style prefix, no ticket ID, no AI attribution. Keep code comments in the same voice: say why, briefly.
Simplifications with a known ceiling carry a `ponytail:` comment naming it.

## Releasing

1. Bump `CFBundleShortVersionString` and increment `CFBundleVersion` in
   `build.sh`.
2. Write `notes/vX.Y.md` (see `notes/v2.1.md` for tone and structure).
3. The owner commits both directly on `main` ("Release X.Y with written
   notes"), not through a PR, and pushes.
4. On a clean local `main` equal to `origin/main`, run `./release.sh vX.Y` on a
   Mac with the Developer ID certificate and the `CurrencyPop` notarytool
   profile (override with `DEVELOPER_ID`, `NOTARY_PROFILE`), with `gh`
   authenticated. `release.sh` builds the local tree, but `gh release create`
   tags the remote `main` HEAD, so the two must match. Then `git fetch --tags`.

Only the owner can do 3–4. An agent prepares 1–2 as uncommitted changes and
stops; it never opens a PR that bumps the version.

Installs from 1.2 on see the update notice within a day; from 2.1 on they can
install it in place.

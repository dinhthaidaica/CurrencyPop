# CurrencyPop

A macOS menu bar popover that converts an amount — or a bit of arithmetic —
between currencies. Click the circled `$` icon, type `1250+300*2`, read the
number, click away. Need a second pair? Add a row. No window, no Dock icon, no
sign-in, no dependencies.

## Install

Download `CurrencyPop.zip` from the
[latest release](https://github.com/dinhthaidaica/CurrencyPop/releases/latest),
unzip it and drag `CurrencyPop.app` to `/Applications`. Releases are signed
and notarised, so it opens with a double-click.

It has no Dock icon and no window. Look for the circled `$` in your
menu bar.

To have it start with your Mac: System Settings → General → Login Items →
**+** → CurrencyPop.

## Build

```sh
./build.sh        # builds CurrencyPop.app next to the script
./build.sh run    # builds, then launches it
./build.sh test   # runs the arithmetic, conversion and decoding checks, and the installer checks
```

Requires Xcode command line tools. There is no Xcode project: `build.sh`
compiles the two Swift files with `swiftc` and assembles the `.app` bundle
by hand, which is the whole reason the source stays this small.

## How it works

- **Rates** come from [frankfurter.dev](https://frankfurter.dev), which serves
  European Central Bank reference rates. No API key. One
  EUR-based table covers every pair by cross rate, refreshed hourly and
  cached in `UserDefaults`, so switching currencies never waits on the
  network and stale rates still convert when offline. VND, which the ECB
  does not publish, comes from fawazahmed0's
  [currency-api](https://github.com/fawazahmed0/exchange-api) (CC0, also
  keyless); the footer shows its own date while a row shows VND,
  and a failed VND fetch keeps the last cached rate.
- **Rows** stack inside the one panel: each has its own amount, a pair and
  any number of further target currencies (**Add currency**), so one amount
  reads in several at once; `+` (⌘N) adds a row below, `×` removes one, and
  the list is stored as JSON in `UserDefaults`, so the panel reopens exactly as you left it.
  One hourly rate refresh serves every row, and past the screen's height the
  rows scroll.
- **Recent** lists the last five conversions in a column on the right, with
  the result at the time. The sidebar button hides it. One is kept when you
  copy a result, or when the panel closes after you changed a row; clicking
  one adds it back as a new row.
- **Arithmetic** in the amount field is evaluated by `NSExpression`, guarded
  by a regex that only admits a complete flat expression. That guard is not
  cosmetic: `NSExpression` raises an Objective-C exception on malformed
  input that Swift cannot catch, and a field being typed into is malformed
  on most keystrokes. Before that, each number has its `.` and `,` sorted
  out: the last of two marks is the decimal (`1.234,56` and `1,234.56`), a
  repeated mark is grouping, and a single mark after one to three digits
  and before exactly three (`1.250`) follows the Mac's locale, while
  `0.125` is always a decimal. An apostrophe (`1’234.50`) is always
  grouping, and Indian grouping (`12,34,567`) reads where the Mac's locale
  writes it. Whenever the field holds a `.` or `,`,
  the `= …` line above it shows how the number was read.
- **Precision** follows the currency, not the size of the number: cents on
  USD and øre on DKK at any magnitude, none on VND or JPY, which have no
  minor unit. ECB rates themselves update once per working day — good for
  travel math and invoices, not for trading.
- **Version**: the bottom of the panel shows the one you are running.
- **Updates** are checked once a day against this repository's releases
  page. When a newer tag exists the panel shows a line with **Install &
  relaunch**, which downloads the release zip and swaps the app in place,
  but only if the new bundle is signed by the same team with the same
  bundle identifier as the running one, and is at least the version its
  tag names. From a folder or bundle it cannot write to, which includes a
  translocated copy, from a build from source, or after a failed install,
  it offers the download link instead; it never installs anything without
  the click. That daily request to `api.github.com`, and the zip that
  Install downloads, are the only network traffic besides the two rate fetches
  (frankfurter.dev and currency-api).

## Files

| File | What it holds |
| --- | --- |
| `Math.swift` | Expression evaluation, cross-rate conversion, formatting, the rate model, the row list, and the update download, signature check and swap. No UI imports, so the checks can run against it. |
| `CurrencyPop.swift` | `MenuBarExtra` scene, the panel and one conversion row. |
| `tests/main.swift` | Plain assertions, run with `./build.sh test`. |
| `build.sh` | Compile, assemble the bundle, ad-hoc sign. |
| `release.sh` | Sign with a Developer ID, notarise, staple, publish a GitHub release. |
| `tools/makeicon.swift` | Regenerates `CurrencyPop.icns`. Only needed if the mark changes. |
| `docs/plan.html` | The design and build plan this was written from. |

## Releasing

```sh
./release.sh v1.0
```

Needs a Developer ID Application certificate in your keychain and a stored
`notarytool` credential profile; `release.sh` explains both at the top and
refuses to start without the certificate. It also refuses when the tag does
not match `CFBundleShortVersionString` in `build.sh`, so bump that first.

## Deliberately left out

Parentheses and `%` in the field, crypto, rate history, a preferences
window, launch at login. Each has a trigger for adding it in
`docs/plan.html`.

## License

MIT. See [LICENSE](LICENSE).

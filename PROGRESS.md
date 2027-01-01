# Progress

Updated 1 January 2027.

## State

Everything in the brief is written: six screens, menu bar, onboarding, alerts, five usage sources, the comparison engine, price monitoring, icon and build script.

**The app itself has not been built or opened on a Mac yet.** It was written on Linux without Xcode. The engine and the tests do run there.

## Verified

- 96 tests: repeated imports, missing data, billing boundaries, rolling resets, currency, shared subscriptions, price changes, recommendations and offline use. They include ₹4,300 + ₹654 = ₹4,954, × 12 = ₹59,448, and a fictional ₹3,499 plan saving ₹1,455 a month or ₹17,460 a year.
- Live prices: all 18 official pages and the exchange rate were read on 1 January 2027.
- Claude Code usage: read from real transcripts. Repeats were folded and a second pass added nothing.
- Status line: turning it on and off restores `settings.json` byte for byte (temporary home folder).
- App code: type-checked, clicked through and drawn with a home-made stand-in for SwiftUI and SwiftData. This catches logic and layout mistakes, not differences from Apple's frameworks.
- Build script: every path run with fake Xcode commands.

## Not verified

- Compiling, opening and using the app on macOS. This includes saved data, Keychain, notifications, launch at login, Liquid Glass and how smooth the motion is.
- Copilot with a real token.
- Codex while signed in. The connection works, but the test machine had no account.
- Real Cursor and GitHub exports. Cursor doesn't document its CSV columns, so the importer follows third-party descriptions and refuses a file it can't read.
- The status line inside a live Claude Code session.

## Next

1. Run `bash scripts/build-app.sh --run` and fix anything the compiler reports.
2. Run the app with `--snapshots <folder>` (see README) and look at each picture.
3. Connect Claude Code, then compare one day's tokens with `/usage` in Claude Code.
4. Import a real Cursor CSV. Column names live in `Usage/CSVImport.swift`.

## Where things are

| Path | What it does |
|---|---|
| `AgentROICore/Usage` | One file per usage source, plus limits and the ledger that removes repeats |
| `AgentROICore/Pricing` | Bundled plans and prices, page readers, change detection |
| `AgentROICore/Finance` | Cost in rupees, billing periods, ROI |
| `AgentROICore/Intelligence` | Workload replay, verdicts, recommendations, alerts |
| `AgentROI/App/AppModel.swift` | State, schedule and every action the screens call |
| `AgentROI/Persistence/Store.swift` | SwiftData |
| `AgentROI/Features` | One file per screen. `MergerView.swift` is the signature animation |

## Rules to keep

- Unknown stays unknown, never zero, and a partly known workload is never called covered.
- Plans are compared by published token prices or by published multiples within one provider. Nothing else is converted.
- Transcripts are only read, and only for counts, model names, times and session IDs.
- Prices change only when an official page says so. A failed check keeps the last verified value.

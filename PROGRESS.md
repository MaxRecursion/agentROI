# Progress

Updated 2 January 2027.

## State

Everything in the brief is written: six screens, menu bar, onboarding, alerts, five usage sources, the comparison engine, price monitoring, icon and build script.

The app builds and runs on macOS 27 with Xcode 27, macOS 26 with Xcode 26 and macOS 15 with Xcode 16. `.github/workflows/mac.yml` checks all three on every push and keeps the built app and pictures of every screen.

`scripts/setup.sh` installs the app on a Mac, or updates it.

## Verified on a real Mac

- All tests. They cover repeated imports, missing data, billing boundaries, rolling resets, currency, shared subscriptions, price changes, recommendations and offline use, including ₹4,300 + ₹654 = ₹4,954, × 12 = ₹59,448, and a fictional ₹3,499 plan saving ₹1,455 a month or ₹17,460 a year.
- Every screen, used with a real mouse and keyboard by `.github/click-test` on all three versions: plan picker, workload slider, filters, sorting, sheets, settings, menu bar, first start, Claude usage and limits, live price check, undo and a small window.
- The setup script, both for a first install and for an update while the app is open.
- A whole life with the app, in a temporary home: onboarding, relaunches, Claude usage and limits, CSV imports, a watched folder, the sample account, deleting and erasing. It uses the real database, a real Keychain entry and the real status line helper, and `settings.json` comes back byte for byte.

## Verified on Linux

- Live prices: all 18 official pages and the exchange rate were read on 1 January 2027.
- Claude Code usage from real transcripts. Repeats were folded and a second pass added nothing.

## Not verified

- Notifications, launch at login, and how smooth the motion is on your own Mac.
- Copilot with a real token.
- Codex while signed in. The connection works, but the test machine had no account.
- Real Cursor and GitHub exports. Cursor doesn't document its CSV columns, so the importer follows third-party descriptions and refuses a file it can't read.
- The status line inside a live Claude Code session.

## Next

1. Connect Claude Code, then compare one day's tokens with `/usage` in Claude Code.
2. Import a real Cursor CSV. Column names live in `Usage/CSVImport.swift`.
3. Connect Copilot with a read-only token and compare the credits with GitHub's billing page.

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

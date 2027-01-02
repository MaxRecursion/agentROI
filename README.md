# Agent ROI

A native Mac app that answers one question from your real usage: can one paid subscription handle your whole coding workload for ₹4,954 a month or less?

## Build and install

You need macOS 15 or later and Xcode 16 or later. Xcode 26 adds Liquid Glass on macOS 26. Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/MaxRecursion/agentROI/main/scripts/setup.sh | bash
```

It gets the code, builds the app, copies it to Applications and opens it. Run it again for a newer version. Closing the window leaves the app running in the menu bar.

Already have the code? `bash scripts/build-app.sh --install --run` does the same from your own copy. Leave out `--install` to keep the app in `dist`.

After a rebuild, macOS may ask once whether Agent ROI can read its own Copilot token from your Keychain. Choose Always Allow.

## First run

1. Confirm the ₹4,300 and ₹654, then split the ₹4,300 if you know the parts. The total never changes, and anything left over stays visible as not split yet.
2. Turn on the sources you're comfortable with. All of them start off.
3. Choose what a replacement must be able to do.

To look around first, choose the sample data. It is fictional, labelled throughout and never saved.

## Sources

| Source | What you do | What is read |
|---|---|---|
| Claude Code usage | Turn it on | Token counts, model names, times and session IDs from `~/.claude/projects`. Prompts, replies and code are skipped. |
| Claude limits | Turn it on | The 5-hour and weekly percentages Claude Code gives its status line. Your existing status line keeps working, and turning this off restores `settings.json`. |
| Copilot | Paste a fine-grained token with **Plan: read-only** | AI credit usage from GitHub's billing API. The token stays in your Keychain. |
| Cursor | Export the usage CSV, then drop it on Subscriptions or watch a folder | There is no personal usage API. |
| Codex | Turn it on | Weekly limit and daily token totals from your own `codex` command. |

Prices are checked weekly on official pages. If a page can't be read, the last verified price stays and is marked.

## Development

```sh
bash scripts/test.sh           # every test, in a temporary home
swift run agentroi-probe live  # reads every official pricing source now
"dist/Agent ROI.app/Contents/MacOS/AgentROI" --snapshots ~/Desktop/agent-roi  # pictures of every screen
"dist/Agent ROI.app/Contents/MacOS/AgentROI" --demo                           # opens the sample account
```

Every push is built and tested on GitHub's Macs by `.github/workflows/mac.yml`, which also keeps the built app and the pictures for download.

`Sources/AgentROICore` holds everything without an interface: usage, pricing, money and recommendations. `Sources/AgentROI` is the app. To add a provider, describe it in `Domain/Provider.swift`, add its plans to `Pricing/SeedCatalog.swift` and its pricing page to the sources there. You can also add one inside the app, in Market Watch.

See [PROGRESS.md](PROGRESS.md) for what has been verified and what hasn't.

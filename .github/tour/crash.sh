#!/bin/bash
# Temporary: repeats the clicks after which the app was gone on macOS 15, then prints the crash report.
set -uo pipefail
mkdir -p "$RUNNER_TEMP/hunt" tour; python3 - "$RUNNER_TEMP/hunt/main.swift" <<'P'
import sys
s = open(".github/click-test/main.swift").read()
head = s[:s.index('print("— Overview")')]
open(sys.argv[1], "w").write(head + '''
start(["--demo"])
use("Today, ₹", until: { shows("You pay ₹4,954 a month") })
use("Sample Plan (fictional), ₹", "Button", "saves", until: { shows("with Sample Plan (fictional) at") })
use("Copilot Pro+, ₹", until: { shows("with Copilot Pro+ at") })
use("ChatGPT Plus, ₹", "Button", "which is under Compare all", until: { find("Alternatives", "Heading") != nil || shows("with ChatGPT Plus at") }); explainCrash()
for round in 1...4 {
    for plan in ["Claude Pro, ₹", "Copilot Pro+, ₹", "Today, ₹"] {
        open("Overview"); use(plan); use("Compare all", "Button", "round \\(round) after \\(plan)", until: { find("Alternatives", "Heading") != nil }); explainCrash()
    }
}
print("no crash"); process.terminate(); try? FileManager.default.removeItem(at: home)
''')
P
xcrun swiftc "$RUNNER_TEMP/hunt/main.swift" -o "$RUNNER_TEMP/hunt/hunt" || exit 1
for try in 1 2; do echo "=== try $try"; "$RUNNER_TEMP/hunt/hunt" "$PWD/dist/Agent ROI.app" "$PWD/tour/crash" 2>&1 | cut -c1-300; done; exit 0

#!/bin/bash
# Temporary: switches plan and screen again and again, once for every variant. hunt.sh <variant>...
set -uo pipefail
mkdir -p "$RUNNER_TEMP/hunt" tour; python3 - "$RUNNER_TEMP/hunt/main.swift" <<'P'
import sys
s = open(".github/click-test/main.swift").read()
head = s[:s.index('print("— Overview")')]
open(sys.argv[1], "w").write(head + '''
var spots: [String: [CGPoint]] = [:]
for variant in CommandLine.arguments.dropFirst(3) {
    setenv("TRIAL", variant, 1); let size = variant.contains("big") ? "big" : "small", blind = variant.contains("blind")
    print("=== \\(variant)"); var done = 0, gone = false
    if blind {
        // Nothing reads the screen in this one, as for most people
        process = Process(); process.executableURL = app.appendingPathComponent("Contents/MacOS/AgentROI"); process.arguments = ["--demo"]
        process.environment = ProcessInfo.processInfo.environment.merging(["AGENTROI_SUPPORT_DIR": support.path, "CLAUDE_CONFIG_DIR": claude.path]) { $1 }
        try? process.run(); wait(4); NSRunningApplication(processIdentifier: process.processIdentifier)?.activate(); wait(1)
    } else {
        start(["--demo"])
        spots[size] = [find("Overview", "StaticText"), find("Copilot Pro+, ₹", "Button"), find("Claude Pro, ₹", "Button"), find("Compare all", "Button")].compactMap { $0?.middle }
    }
    guard let spot = spots[size], spot.count == 4 else { print("something is missing", spots); process.terminate(); wait(1); continue }
    for round in 0..<14 { for plan in [1, 2] where !gone {
        click(at: spot[0]); wait(0.45); click(at: spot[plan]); wait(0.15 + 0.2 * Double(round % 4)); click(at: spot[3]); wait(0.45)
        if process.isRunning { done += 1 } else { gone = true }
    } }
    if !gone, !blind { print("on Alternatives:", find("Alternatives", "Heading") != nil) }
    if !gone { kill(process.processIdentifier, SIGUSR1); wait(0.5); process.terminate() }
    print(gone ? "GONE after \\(done) switches" : "alive after \\(done) switches"); wait(1)
}
''')
P
xcrun swiftc "$RUNNER_TEMP/hunt/main.swift" -o "$RUNNER_TEMP/hunt/hunt" || exit 1
"$RUNNER_TEMP/hunt/hunt" "$PWD/dist/Agent ROI.app" "$PWD/tour/hunt" "$@" 2>&1 | cut -c1-260 | awk '/^HOST/ && s[$0]++ { next } { print }' | head -150; exit 0

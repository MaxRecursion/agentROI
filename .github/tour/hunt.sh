#!/bin/bash
# Temporary: switches plan and screen again and again, to see whether the app survives. hunt.sh <trial>
set -uo pipefail
mkdir -p "$RUNNER_TEMP/hunt" tour; python3 - "$RUNNER_TEMP/hunt/main.swift" <<'P'
import sys
s = open(".github/click-test/main.swift").read()
head = s[:s.index('print("— Overview")')]
open(sys.argv[1], "w").write(head + '''
func quick(_ label: String, until isTrue: () -> Bool) { if let node = find(label, "Button") ?? find(label, "StaticText") { click(at: node.middle) }; for _ in 0..<20 where !isTrue() { wait(0.05) } }
var gone = 0
for life in 1...4 {
    start(["--demo"]); var switches = 0
    life: for round in 0..<8 {
        for plan in ["Copilot Pro+, ₹", "Claude Pro, ₹"] {
            quick("Overview") { find("Right now", "Heading") != nil }; wait(0.3); quick(plan) { true }; wait(0.15 + 0.2 * Double(round % 4)); quick("Compare all") { find("Alternatives", "Heading") != nil }; wait(0.3)
            if !process.isRunning { gone += 1; print("GONE in life \\(life), round \\(round), after \\(plan)"); break life }
            switches += 1
        }
    }
    print("life \\(life): \\(switches) switches"); if process.isRunning { process.terminate() }; wait(1)
}
print("gone \\(gone) of 4 lives")
''')
P
xcrun swiftc "$RUNNER_TEMP/hunt/main.swift" -o "$RUNNER_TEMP/hunt/hunt" || exit 1
TRIAL=$1 "$RUNNER_TEMP/hunt/hunt" "$PWD/dist/Agent ROI.app" "$PWD/tour/hunt" 2>&1 | cut -c1-260 | head -120; exit 0

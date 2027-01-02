#!/bin/bash
# Temporary: chooses a plan and opens Alternatives a moment later, again and again, and reports the layout passes it took. hunt.sh <variant>...
set -uo pipefail
mkdir -p "$RUNNER_TEMP/hunt" tour; export TURNS="$RUNNER_TEMP/hunt/turn" TRACES="$PWD/tour"; python3 - "$RUNNER_TEMP/hunt/main.swift" <<'P'
import sys
s = open(".github/click-test/main.swift").read()
head = s[:s.index('print("— Overview")')]
open(sys.argv[1], "w").write(head + '''
let turns = ProcessInfo.processInfo.environment["TURNS"]!, waits = [0.45, 0.6, 0.75, 0.9, 1.05]
func most() -> String { try? FileManager.default.removeItem(atPath: turns); kill(process.processIdentifier, SIGUSR2); wait(0.12); return (try? String(contentsOfFile: turns, encoding: .utf8)) ?? "" }
for variant in CommandLine.arguments.dropFirst(3) {
    setenv("TRIAL", variant, 1); print("=== \\(variant)")
    start(["--demo"])
    let spot = [find("Overview", "StaticText"), find("Copilot Pro+, ₹", "Button"), find("Claude Pro, ₹", "Button"), find("Compare all", "Button")].compactMap { $0?.middle }
    guard spot.count == 4 else { print("something is missing", spot); process.terminate(); wait(1); continue }
    var found: [Double: [String]] = [:], all: [Int] = [], done = 0; wait(1.5); _ = most()
    for round in 0..<40 where process.isRunning {
        let pause = waits[round % waits.count]
        click(at: spot[0]); wait(0.5); click(at: spot[1]); wait(0.9); click(at: spot[2]); wait(pause); click(at: spot[3]); wait(0.75)
        let numbers = most().split(separator: " ").compactMap { Int($0) }; done += 1
        if numbers.count == 4 { all.append(numbers[0]); if numbers[0] >= 8 { found[pause, default: []].append("\\(numbers[0])/\\(numbers[1]) in \\(numbers[3]) ms") } }
    }
    if process.isRunning { kill(process.processIdentifier, SIGINFO); wait(0.3) }
    let sorted = all.sorted()
    print(process.isRunning ? "alive" : "GONE", "after \\(done) rounds; passes middle \\(sorted.isEmpty ? 0 : sorted[sorted.count / 2]), most \\(sorted.last ?? 0); rounds with 8 or more: \\(all.filter { $0 >= 8 }.count), 30 or more: \\(all.filter { $0 >= 30 }.count)")
    for pause in waits { if let list = found[pause] { print("  \\(pause) s:", list.joined(separator: ", ")) } }
    if process.isRunning { process.terminate() }; wait(1)
}
''')
P
xcrun swiftc "$RUNNER_TEMP/hunt/main.swift" -o "$RUNNER_TEMP/hunt/hunt" || exit 1
"$RUNNER_TEMP/hunt/hunt" "$PWD/dist/Agent ROI.app" "$PWD/tour/hunt" "$@" 2>&1 | cut -c1-900 | head -80; ls -la tour | tail -12
for f in tour/loop-*.txt; do [ -s "$f" ] && { echo "== $f"; grep -n "Call graph" -A3 "$f" | head -4 | cut -c1-160; }; done; exit 0

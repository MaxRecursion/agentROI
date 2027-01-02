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
    wait(1.5); _ = most()
    func report(_ what: String, _ all: [Int], _ done: Int) {
        let sorted = all.sorted()
        print("\\(what):", process.isRunning ? "alive" : "GONE", "after \\(done) rounds; passes middle \\(sorted.isEmpty ? 0 : sorted[sorted.count / 2]), most \\(sorted.last ?? 0); rounds with 20 or more: \\(all.filter { $0 >= 20 }.count), 30 or more: \\(all.filter { $0 >= 30 }.count), 60 or more: \\(all.filter { $0 >= 60 }.count)")
    }
    func turns(_ count: Int, _ what: String, _ round: (Int) -> Void) {
        var all: [Int] = [], done = 0
        for index in 0..<count where process.isRunning { round(index); let numbers = most().split(separator: " ").compactMap { Int($0) }; done += 1; if numbers.count == 4 { all.append(numbers[0]) } }
        report(what, all, done)
    }
    // What ended the app before: a plan, another plan, and Alternatives while the ribbons still move
    turns(50, "choosing, then Compare all") { round in
        click(at: spot[0]); wait(0.5); click(at: spot[1]); wait(0.9); click(at: spot[2]); wait(waits[round % waits.count]); click(at: spot[3]); wait(0.75)
    }
    // Every screen after another, sooner than the last one has settled
    let keys: [CGKeyCode] = [18, 19, 20, 21, 23, 22], pauses = [0.12, 0.2, 0.3, 0.42, 0.6]
    turns(50, "hurrying through the screens") { round in
        for step in 0..<6 { key(keys[(round * 5 + step * (round % 2 == 0 ? 1 : 5)) % 6], .maskCommand); wait(pauses[(round + step) % 5]) }
    }
    turns(25, "choosing, then any screen") { round in
        key(18, .maskCommand); wait(0.45); click(at: spot[1 + round % 2]); wait(waits[round % 5] - 0.3); key(keys[1 + round % 5], .maskCommand); wait(0.5)
    }
    if process.isRunning { kill(process.processIdentifier, SIGINFO); wait(0.3); process.terminate() }; wait(1)
}
''')
P
xcrun swiftc "$RUNNER_TEMP/hunt/main.swift" -o "$RUNNER_TEMP/hunt/hunt" || exit 1
"$RUNNER_TEMP/hunt/hunt" "$PWD/dist/Agent ROI.app" "$PWD/tour/hunt" "$@" 2>&1 | cut -c1-900 | head -80; ls -la tour | tail -12
exit 0

#!/bin/bash
# Temporary: opens the built app and uses it the way a person would. Pictures and notes go to ./tour.
set -uo pipefail
out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; ax="$RUNNER_TEMP/ax"
xcrun swiftc -O .github/tour/ax.swift -o "$ax" || exit 1
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"
mkdir -p "$CLAUDE_CONFIG_DIR/projects/p"
shot() { screencapture -x "$out/$1.png"; }
say() { echo "== $*" | tee -a "$out/notes.txt"; }
run() { "$@" 2>&1 | tee -a "$out/notes.txt"; }
start() { "$app/Contents/MacOS/AgentROI" "$@" >> "$out/app.log" 2>&1 & pid=$!; sleep 5; run "$ax" focus; }
alive() { kill -0 $pid 2>/dev/null && say "running" || say "NOT RUNNING"; }
quit() { "$ax" key 12 cmd; for i in 1 2 3 4 5 6; do kill -0 $pid 2>/dev/null || { say "quit cleanly"; return; }; sleep 1; done; say "DID NOT QUIT"; kill -9 $pid; }
film() { screencapture -x -v -V "$2" "$out/$1.mov" >/dev/null 2>&1 & filming=$!; sleep 1.2; }

say "sample account"; start --demo; run "$ax" trust; alive; shot 01-overview; run "$ax" dump > /dev/null; "$ax" dump > "$out/overview.txt"
film merge 6; run "$ax" click "Today"; sleep 2; run "$ax" click "Copilot Pro+"; wait $filming; shot 02-copilot
film slider 5; run "$ax" drag "Workload" 0.33 1.0; wait $filming; shot 03-double
n=2; for screen in usage subscriptions alternatives market settings; do code=(0 18 19 20 21 23 22); run "$ax" key ${code[$n]} cmd; sleep 2.5; shot "1$n-$screen"; "$ax" dump > "$out/$screen.txt"; n=$((n+1)); done
run "$ax" key 18 cmd; sleep 1; run "$ax" menubar; sleep 1.5; shot 20-menubar; run "$ax" key 53; sleep 0.5
say "close the window"; run "$ax" key 13 cmd; sleep 1; alive; run "$ax" trust; run "$ax" menubar; sleep 1.2; run "$ax" click "Open Agent ROI"; sleep 1.5; run "$ax" trust; shot 21-reopened
quit

say "a real account"; start; shot 30-onboarding; "$ax" dump > "$out/onboarding.txt"
for step in 1 2 3; do run "$ax" click "Continue"; sleep 1.5; shot "3$step-onboarding"; done
run "$ax" click "See the answer"; sleep 3; shot 34-answer; "$ax" dump > "$out/answer.txt"; quit
say "open it again"; start; shot 40-relaunch; "$ax" dump > "$out/relaunch.txt"; grep -c "What do you pay for AI" "$out/relaunch.txt" | sed 's/^/onboarding shown again: /' | tee -a "$out/notes.txt"; quit
ls -la "$AGENTROI_SUPPORT_DIR" | tee -a "$out/notes.txt"; echo "--- app log"; tail -30 "$out/app.log"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i agentroi | sed 's/^/CRASH REPORT: /' | tee -a "$out/notes.txt"
exit 0

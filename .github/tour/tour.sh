#!/bin/bash
# Temporary: opens the built app and uses it the way a person would. Pictures and notes go to ./tour.
set -uo pipefail
out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; ax="$RUNNER_TEMP/ax"
xcrun swiftc -O .github/tour/ax.swift -o "$ax" || exit 1
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"
mkdir -p "$CLAUDE_CONFIG_DIR/projects/p"
defaults write com.apple.dock autohide -bool true; killall Dock
shot() { screencapture -x "$out/$1.png"; }
window() { screencapture -x -o -l "$("$ax" window)" "$out/$1.png" || shot "$1"; }
say() { echo "== $*" | tee -a "$out/notes.txt"; }
run() { "$@" 2>&1 | tee -a "$out/notes.txt"; }
start() { "$app/Contents/MacOS/AgentROI" "$@" >> "$out/app.log" 2>&1 & pid=$!; sleep 5; "$ax" focus; }
alive() { kill -0 $pid 2>/dev/null && say "running" || say "NOT RUNNING"; }
load() { say "load, $1: $(top -l 3 -s 3 -pid $pid -stats cpu,mem,threads | tail -1)"; }
quit() { "$ax" key 12 cmd; for i in 1 2 3 4 5 6; do kill -0 $pid 2>/dev/null || { say "quit cleanly"; return; }; sleep 1; done; say "DID NOT QUIT"; kill -9 $pid; }
film() { screencapture -x -v -V "$2" "$out/$1.mov" >/dev/null 2>&1 & filming=$!; sleep 1.5; }

say "a small screen"; start --demo; alive; "$ax" dump > "$out/overview.txt"; head -1 "$out/overview.txt" | tee -a "$out/notes.txt"; shot 00-small-screen; quit
run "$ax" display; sleep 2
say "a normal screen"; start --demo; run "$ax" trust; "$ax" dump | head -1 | tee -a "$out/notes.txt"; shot 01-screen; window 01-overview
say "which clicks count"; run "$ax" state
run "$ax" press "Today"; sleep 1.5; run "$ax" state
run "$ax" click "Sample Plan (fictional), ₹3,499"; sleep 1.5; run "$ax" state
run "$ax" rawclick "Today"; sleep 1.5; run "$ax" state
film merge 6; run "$ax" click "Copilot Pro+"; sleep 2; run "$ax" state; run "$ax" click "Sample Plan (fictional), ₹3,499"; wait $filming; window 02-picked
film slider 5; run "$ax" drag "Workload" 0.33 1.0; wait $filming; window 03-double; run "$ax" state; run "$ax" press "Current"; sleep 1
load "overview, highlight flowing"; sleep 8; load "overview at rest"
say "smallest window"; run "$ax" size 960 600; window 04-smallest-overview
n=2; codes=(0 18 19 20 21 23 22); for screen in usage subscriptions alternatives market settings; do "$ax" key ${codes[$n]} cmd; sleep 2; window "0$((n+3))-smallest-$screen"; n=$((n+1)); done
run "$ax" size 1320 900
n=2; for screen in usage subscriptions alternatives market settings; do "$ax" key ${codes[$n]} cmd; sleep 2.5; window "1$n-$screen"; "$ax" dump > "$out/$screen.txt"; n=$((n+1)); done
say "menu bar with the window closed"; "$ax" key 18 cmd; sleep 1; "$ax" key 13 cmd; sleep 1; alive; run "$ax" trust; sleep 2; load "window closed"
run "$ax" menubar; sleep 1.5; shot 20-menubar; "$ax" dump > "$out/menubar.txt"; run "$ax" press "Open Agent ROI"; sleep 2; run "$ax" trust; shot 21-reopened
quit

say "a real account"; start; window 30-onboarding
for step in 1 2 3; do run "$ax" press "Continue"; sleep 1.5; window "3$step-onboarding"; "$ax" dump > "$out/onboarding$step.txt"; done
run "$ax" press "See the answer"; say "quit at once, while it is still saving"; quit
say "open it again"; start; window 40-relaunch; "$ax" dump > "$out/relaunch.txt"; grep -c "What do you pay for AI" "$out/relaunch.txt" | sed 's/^/onboarding shown again: /' | tee -a "$out/notes.txt"; grep -m3 -E "Heading|You pay" "$out/relaunch.txt" | tee -a "$out/notes.txt"; quit
ls "$AGENTROI_SUPPORT_DIR" | tee -a "$out/notes.txt"; echo "--- app log"; tail -30 "$out/app.log"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i agentroi | sed 's/^/CRASH REPORT: /' | tee -a "$out/notes.txt"
exit 0

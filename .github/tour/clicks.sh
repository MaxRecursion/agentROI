#!/bin/bash
# Temporary: where the time goes while the picture moves, and the two permissions macOS asks about.
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"
xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
"$app/Contents/MacOS/AgentROI" --demo > "$out/app.log" 2>&1 & pid=$!; sleep 10; "$ax" focus
profile() { sample $pid 6 1 -mayDie -file "$out/$1.txt" > /dev/null 2>&1 & s=$!; }
echo "=== dragging"; profile slider; for i in 1 2 3 4 5 6; do "$ax" drag Workload 0.05 0.95; "$ax" drag Workload 0.95 0.05; kill -0 $s 2>/dev/null || break; done; wait $s
"$ax" press Current; sleep 2
echo "=== merging"; profile merge; for i in 1 2 3 4 5 6; do "$ax" press "Today"; sleep 1.2; "$ax" press "Copilot Pro+"; sleep 1.2; kill -0 $s 2>/dev/null || break; done; wait $s
echo "=== notifications"; "$ax" key 43 cmd; sleep 2; "$ax" press "Allow notifications"; sleep 3; screencapture -x "$out/notify-asked.png"
center=$(pgrep -x NotificationCenter | head -1); AX_PID=$center "$ax" tree Allow | head -60; sleep 2; screencapture -x "$out/notify-allowed.png"
"$ax" dump | grep -iE "notification" | cut -c1-200
echo "=== open at login"; "$ax" press "Open at login"; sleep 2; "$ax" dump | grep -iE "Open at login|approve|login items" | cut -c1-200; sudo sfltool dumpbtm 2>/dev/null | grep -i -B3 -A9 "agent ROI" | head -30
"$ax" press "Open at login"; sleep 1; "$ax" dump | grep -iE "Open at login" | cut -c1-200
kill $pid; exit 0

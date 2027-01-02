#!/bin/bash
# Temporary: how evenly do the animations run?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
sysctl -n machdep.cpu.brand_string hw.ncpu | tr '\n' ' '; echo
"$app/Contents/MacOS/AgentROI" --demo > "$out/frames.log" 2>&1 & pid=$!; export AX_PID=$pid; sleep 4; "$ax" focus > /dev/null; "$ax" resize 1320 900; sleep 1
measure() { kill -USR1 $pid; sleep 0.2; : > "$out/frames.log"; "${@:2}" > /dev/null; kill -USR1 $pid; sleep 0.3; echo "$1: $(grep FRAMES "$out/frames.log" | tail -1)"; }
drags() { for i in 1 2; do "$ax" fastdrag Workload 0.1 0.9; "$ax" fastdrag Workload 0.9 0.1; done; }
pills() { for p in "Copilot Pro+" "Claude Pro" "Copilot Pro" "Sample Plan"; do "$ax" handclick "$p"; sleep 0.9; done; }
screens() { for k in 19 20 21 23 22 18; do "$ax" key $k cmd; sleep 0.7; done; }
wheel() { "$ax" wheel; }
for round in 1 2; do
  measure "nothing moves" sleep 2; measure "slider" drags; measure "switching plans" pills; measure "scrolling the overview" wheel; measure "changing screens" screens
done
"$ax" key 21 cmd; sleep 1; measure "scrolling alternatives" wheel; measure "slider in alternatives" drags; "$ax" key 19 cmd; sleep 1; measure "scrolling usage" wheel
"$ax" key 18 cmd; sleep 1; (drags > /dev/null; drags > /dev/null; drags > /dev/null) & sample $pid 4 -file "$out/slider.txt" > /dev/null 2>&1; wait %2 2>/dev/null
kill $pid; exit 0

#!/bin/bash
# Temporary: which building block stops a mouse click? Uses the app built by an earlier run.
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"
xcrun swiftc .github/tour/ax.swift -o "$ax" & one=$!
xcrun swiftc -parse-as-library .github/tour/control.swift -o "$RUNNER_TEMP/control" & two=$!
ditto -x -k "got/Agent ROI.zip" got/app; wait $one || exit 1; wait $two || exit 1
"$ax" display
echo "=== control app"
"$RUNNER_TEMP/control" > "$out/control.log" 2>&1 & pid=$!; export AX_PID=$pid; sleep 3
"$ax" selected | tee -a "$out/control.log"; screencapture -x "$out/c1.png"
for name in "Standard" "Plain" "Bare 1" "Bare 2" "Glass 1" "Glass 2" "Lit 1" "Lit 2" "Row two"; do
  for way in click handclick; do echo "-- $way $name" >> "$out/control.log"; "$ax" $way "$name" > /dev/null || echo "missing" >> "$out/control.log"; sleep 0.4; done
done
"$ax" selected | tee -a "$out/control.log"; screencapture -x "$out/c2.png"; kill $pid; cat "$out/control.log"
echo "=== real app"
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
"got/app/Agent ROI.app/Contents/MacOS/AgentROI" --demo & pid=$!; export AX_PID=$pid; sleep 5; "$ax" focus
"$ax" selected; "$ax" state; screencapture -x "$out/r1.png"
for way in click handclick; do for name in "Today" "Copilot Pro+" "Sample Plan (fictional), ₹3,499"; do "$ax" $way "$name"; sleep 1.2; "$ax" state; done; done
"$ax" handclick "Usage"; sleep 1; "$ax" selected; screencapture -x "$out/r2.png"
"$ax" key 18 cmd; sleep 1; "$ax" handclick "Show the evidence"; sleep 1; screencapture -x "$out/r3.png"; kill $pid; exit 0

#!/bin/bash
# Temporary: does the window have focus when it opens, and does a badge hide a row's tag?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"
xcrun swiftc .github/tour/ax.swift -o "$ax" & one=$!
xcrun swiftc -parse-as-library .github/tour/control.swift -o "$RUNNER_TEMP/control" & two=$!
ditto -x -k "got/Agent ROI.zip" got/app; wait $one || exit 1; wait $two || exit 1
"$ax" display
for rows in badge-last tag-last; do
  echo "=== control, rows $rows"
  ROWS=$rows "$RUNNER_TEMP/control" > "$out/control-$rows.log" 2>&1 & pid=$!; export AX_PID=$pid; sleep 2.5
  "$ax" front; "$ax" selected; "$ax" handclick "Row two"; sleep 0.5; "$ax" selected; screencapture -x "$out/c-$rows.png"; kill $pid; grep fired "$out/control-$rows.log"
done
app="$PWD/got/app/Agent ROI.app"; unset AX_PID
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
try() {
  for name in "Today" "Copilot Pro+" "Sample Plan (fictional), ₹3,499" "Today" "Compare all"; do "$ax" handclick "$name"; sleep 1.2; "$ax" state; done
  "$ax" front; "$ax" key 18 cmd; sleep 1; "$ax" front; "$ax" handclick "Copilot Pro+"; sleep 1.2; "$ax" state
}
echo "=== real app, opened like Finder does"
open --env AGENTROI_SUPPORT_DIR="$AGENTROI_SUPPORT_DIR" --env CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR" "$app" --args --demo; sleep 5
"$ax" front; try; screencapture -x "$out/open.png"; pkill -x AgentROI; sleep 1
echo "=== real app, started from the shell"
"$app/Contents/MacOS/AgentROI" --demo & sleep 5; "$ax" front; "$ax" focus; "$ax" front; try; pkill -x AgentROI; exit 0

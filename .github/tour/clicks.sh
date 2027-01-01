#!/bin/bash
# Temporary: switch off one ingredient at a time and click a plan, then profile the workload slider.
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"
xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display
app="$PWD/dist/Agent ROI.app"
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
for trial in none light merger workload glass mask plain help traits match shape fixed; do
  TRIAL=$trial "$app/Contents/MacOS/AgentROI" --demo > "$out/$trial.log" 2>&1 & pid=$!; sleep 3; "$ax" focus; sleep 0.3
  "$ax" handclick "Today" > /dev/null; sleep 0.4; "$ax" handclick "Copilot Pro+" > /dev/null; sleep 0.4
  echo "=== without $trial: fired $(grep -c FIRED "$out/$trial.log") of 2"; [ $trial = none ] && cat "$out/$trial.log"
  kill $pid; wait $pid 2>/dev/null
done
echo "=== slider profile"
"$app/Contents/MacOS/AgentROI" --demo > /dev/null 2>&1 & pid=$!; sleep 12; "$ax" focus
sample $pid 4 1 -mayDie -file "$out/slider.txt" > /dev/null 2>&1 & s=$!; sleep 0.4
"$ax" drag "Workload" 0.33 1.0; "$ax" drag "Workload" 1.0 0.1; "$ax" drag "Workload" 0.1 0.9; wait $s
top -l 2 -s 1 -pid $pid -stats cpu | tail -1; kill $pid
sed -n '/Call graph/,/Total number/p' "$out/slider.txt" | head -5; exit 0

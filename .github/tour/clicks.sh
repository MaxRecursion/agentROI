#!/bin/bash
# Temporary: which change makes the space around a label hear a click, how the menu bar panel closes, and how fast the small window is.
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"
xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
begin() { TRIAL=$1 "$app/Contents/MacOS/AgentROI" ${2:-} > "$out/$1.log" 2>&1 & pid=$!; sleep 3; "$ax" focus; sleep 0.3; }
finish() { kill $pid; wait $pid 2>/dev/null; }
echo "=== space around a label: picker fired of 4, subscription row fired of 4"
for trial in none fill fillshape over hover interaction nopad group still; do
  begin $trial --demo
  for name in "Today" "Copilot Pro+" "Today" "ChatGPT Plus"; do "$ax" handclick "$name" > /dev/null; sleep 0.5; done
  "$ax" key 20 cmd; sleep 1.2; for i in 1 2 3 4; do "$ax" handclick "Claude Pro, ₹" > /dev/null; sleep 0.7; done
  echo "$trial: picker $(grep -c FIRED "$out/$trial.log"), row $(grep -c "ROW Claude" "$out/$trial.log")"; finish
done
echo "=== closing the menu bar panel"
for trial in m-none m-dismiss m-order m-close m-click; do
  begin $trial --demo
  "$ax" menuclick > /dev/null; sleep 1; a=$("$ax" has "Open Agent ROI"); "$ax" handclick "Open Agent ROI" > /dev/null; sleep 1; b=$("$ax" has "Open Agent ROI")
  "$ax" menuclick > /dev/null; sleep 1; c=$("$ax" has "Open Agent ROI"); "$ax" key 53 > /dev/null; sleep 0.5
  echo "$trial: opens $a, still there after Open Agent ROI: $b, opens again with one click: $c"; grep -E "windows" "$out/$trial.log" | head -2 | cut -c1-300; finish
done
dump() { perl -e 'alarm 2; exec @ARGV' "$ax" dump 2>/dev/null; }
small() {
  "$ax" key 18 cmd; sleep 1; "$ax" size 960 600
  local codes=(19 20 21 23 22 18) names=(Usage Subscriptions Alternatives "Market Watch" Settings "Right now")
  for i in 0 1 2 3 4 5; do
    local began=$(perl -MTime::HiRes=time -e 'printf "%.1f", time') shown=no; "$ax" key ${codes[$i]} cmd
    for try in 1 2 3 4; do sleep 0.3; if dump | grep -q "Heading .*${names[$i]}"; then shown=yes; break; fi; done
    if [ $shown = no ]; then sample $pid 2 1 -mayDie -file "$out/$1-slow-$i.txt" > /dev/null 2>&1; dump | grep -q "Heading .*${names[$i]}" && shown="yes, late"; fi
    echo "$1 ${names[$i]}: $shown after $(perl -MTime::HiRes=time -e "printf '%.1f', time - $began") s, cpu $(ps -o %cpu= -p $pid)"
  done
}
echo "=== the smallest window"; begin small --demo; small demo
echo "=== slider profile"; "$ax" size 1320 900; sleep 1
sample $pid 5 1 -mayDie -file "$out/slider.txt" > /dev/null 2>&1 & s=$!; sleep 1
"$ax" drag "Workload" 0.33 1.0; "$ax" drag "Workload" 1.0 0.1; "$ax" drag "Workload" 0.1 0.9; "$ax" drag "Workload" 0.9 0.2; wait $s; finish
exit 0

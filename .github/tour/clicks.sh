#!/bin/bash
# Temporary: where exactly does a click have to land?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"
xcrun swiftc -parse-as-library .github/tour/control.swift -o "$RUNNER_TEMP/control" & xcrun swiftc .github/tour/ax.swift -o "$ax" & wait
"$ax" display
"$RUNNER_TEMP/control" > "$out/control.log" 2>&1 & pid=$!; sleep 3; export AX_PID=$pid; "$ax" focus; screencapture -x "$out/control.png"
echo "=== which buttons hear a click (centre, on the text, at the edge)"
for row in None Well Material Overlay Shadow Glass Behind; do line="$row:"; for kind in plain bare filled outer hover; do line="$line  $kind"; for place in centre text edge; do
  before=$(grep -c fired "$out/control.log"); "$ax" handclick "$row $kind" $place > /dev/null; sleep 0.15
  if [ "$(grep -c fired "$out/control.log")" -gt "$before" ]; then line="$line yes"; else line="$line NO"; fi; done; done; echo "$line"; done
kill $pid; unset AX_PID
# How long does each screen take to appear in the smallest window? Anything over two seconds is sampled.
small() {
  "$ax" key 18 cmd; sleep 1; "$ax" size 960 600
  local codes=(19 20 21 23 22 18) names=(Usage Subscriptions Alternatives "Market Watch" Settings "Right now")
  for i in 0 1 2 3 4 5; do
    local began=$(perl -MTime::HiRes=time -e 'printf "%.1f", time') shown=no; "$ax" key ${codes[$i]} cmd
    for try in 1 2 3 4; do sleep 0.4; if timeout_dump | grep -q "Heading .*${names[$i]}"; then shown=yes; break; fi; done
    if [ $shown = no ]; then sample $pid 3 1 -mayDie -file "$out/$1-slow-$i.txt" > /dev/null 2>&1; timeout_dump | grep -q "Heading .*${names[$i]}" && shown="yes, late"; fi
    echo "$1 ${names[$i]}: $shown after $(perl -MTime::HiRes=time -e "printf '%.1f', time - $began") s, cpu $(ps -o %cpu= -p $pid)"
  done
}
# A frozen app doesn't answer, so give up after two seconds.
timeout_dump() { perl -e 'alarm 2; exec @ARGV' "$ax" dump 2>/dev/null; }
if [ -d built ]; then
  mkdir -p dist && ditto -x -k "built/Agent ROI.zip" dist
  export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
  "dist/Agent ROI.app/Contents/MacOS/AgentROI" --demo > "$out/app.log" 2>&1 & pid=$!; sleep 6; "$ax" focus
  echo "=== the real app"; for place in centre text edge; do "$ax" press "Sample Plan (fictional), ₹3,499" > /dev/null; sleep 1; "$ax" handclick "Today" $place; sleep 1; "$ax" state; done
  echo "=== a small window, sample account"; small demo
  kill $pid; sleep 1
  "dist/Agent ROI.app/Contents/MacOS/AgentROI" >> "$out/app.log" 2>&1 & pid=$!; sleep 5; "$ax" focus
  for step in Continue Continue Continue "See the answer"; do "$ax" press "$step" > /dev/null; sleep 0.8; done
  echo "=== a small window, real account"; small real
  kill -9 $pid
fi; exit 0

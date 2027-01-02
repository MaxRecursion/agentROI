#!/bin/bash
# Temporary: what takes the clicks meant for the plan picker, and how does the menu bar panel close?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"
xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display
export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
begin() { log="$out/$(echo "$1" | tr ',+' '-p').log"; TRIAL=$1 "$app/Contents/MacOS/AgentROI" --demo > "$log" 2>&1 & pid=$!; export AX_PID=$pid; sleep 2.7; "$ax" focus; sleep 0.2; }
finish() { kill $pid; wait $pid 2>/dev/null; }
echo "=== points that answer"; begin none; "$ax" map "Today" "$log" 48; "$ax" map "Copilot Pro+" "$log"; finish
begin none; "$ax" key 20 cmd; sleep 1.2; "$ax" handclick "Claude Pro, ₹" > /dev/null; sleep 0.8; echo "opened a row: $(grep -c "FIRED row" "$log")"; "$ax" map "Claude Pro, ₹" "$log"; finish
echo "=== parts switched off: picker fired of 2"
for trial in none noglass behind header facts rest scroll notice moves first all all,+header all,+merger all,+workload all,+facts all,+light all,+rest all,+scroll all,+notice all,+moves all,+first all,+mask all,+match all,+shape all,+fixed all,+help all,+traits; do
  begin $trial; "$ax" handclick "Today" > /dev/null; sleep 0.3; "$ax" handclick "Copilot Pro+" > /dev/null; sleep 0.3
  echo "$trial: $(grep -c FIRED "$log")"; [ $trial = all ] && screencapture -x "$out/all.png"; finish
done
echo "=== slider profile"; begin none; "$ax" drag "Workload" 0.33 0.9
sample $pid 4 1 -mayDie -file "$out/slider.txt" > /dev/null 2>&1 & s=$!
while kill -0 $s 2>/dev/null; do "$ax" drag "Workload" 0.9 0.2; "$ax" drag "Workload" 0.2 0.9; done; finish
echo "=== closing the menu bar panel"
for trial in m-none m-dismiss m-order m-close m-click; do
  begin $trial; "$ax" menuclick > /dev/null; sleep 0.8; a=$("$ax" has "Open Agent ROI"); "$ax" panel; [ $trial = m-none ] && screencapture -x "$out/menu.png"
  "$ax" handclick "Open Agent ROI" > /dev/null; sleep 0.8; b=$("$ax" has "Open Agent ROI"); "$ax" menuclick > /dev/null; sleep 0.8; c=$("$ax" has "Open Agent ROI")
  echo "$trial: opens $a, still there after Open Agent ROI: $b, opens again with one click: $c"; grep -E "WINDOWS" "$log" | head -1 | cut -c1-300; finish
done
exit 0

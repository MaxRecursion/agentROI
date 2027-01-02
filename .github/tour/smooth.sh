#!/bin/bash
# Temporary: how evenly do the animations run, and what holds them up?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
# The machine does other things right after a build, and they would count as ours.
quiet() { for i in $(seq 1 12); do idle=$(top -l 2 -n 0 -s 2 | grep "CPU usage" | tail -1 | sed -E 's/.* ([0-9]+)[.0-9]*% idle.*/\1/'); [ "${idle:-0}" -ge 80 ] && break; done; echo "  (machine ${idle}% idle)"; }
launch() { TRIAL="frames,$1" "$app/Contents/MacOS/AgentROI" --demo > "$out/${2:-$1}.log" 2>&1 & pid=$!; export AX_PID=$pid; log="$out/${2:-$1}.log"; sleep 3.5; "$ax" focus > /dev/null; sleep 0.5; quiet; }
quit() { kill $pid; wait $pid 2>/dev/null; }
report() { local n; n=$(grep -ac FRAMES "$log"); kill -USR1 $pid; for i in $(seq 1 60); do [ "$(grep -ac FRAMES "$log")" -gt "$n" ] && break; sleep 0.05; done; }
measure() { report; "${@:2}" > /dev/null; report; echo "$1: $(grep -a FRAMES "$log" | tail -1 | sed 's/FRAMES //')"; }
profile() { ("${@:2}" > /dev/null &); sleep 0.3; sample $pid 3 -file "$out/profile-$1.txt" > /dev/null 2>&1; sleep 2; }
# Where things are. The screen is only read here, because reading it makes the app slower.
launch places; "$ax" dump > "$out/overview.txt"; "$ax" key 21 cmd; sleep 1.5; "$ax" dump > "$out/alternatives.txt"; quit
bar() { grep -a "Slider.*Workload" "$out/$1.txt" | head -1 | sed -E 's/^ *Slider ([0-9]+),([0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/' | awk '{ print $1 + 12, $1 + $3 - 12, $2 + $4 / 2 }'; }
spot() { grep -aE "Button [0-9]+,[0-9]+ [0-9]+×[0-9]+ .*$2" "$out/$1.txt" | head -1 | sed -E 's/^ *Button ([0-9]+),([0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/' | awk '{ print $1 + 40, $2 + $4 / 2 }'; }
overview=$(bar overview); other=$(bar alternatives)
a=$(spot overview "Copilot Pro\+, ₹"); b=$(spot overview "Claude Pro, ₹"); d=$(spot alternatives "Claude Pro, "); e=$(spot alternatives "Copilot Pro\+, ")
echo "sliders: $overview | $other; plans: $a | $b; rows: $d | $e"
for trial in $1; do
  launch $trial; echo "=== $trial"
  case $trial in now|sized|bare)
    measure "  slider on Overview, sample plan" "$ax" slide $overview 4
    for k in "$a" "$b"; do measure "  choosing a plan" bash -c "'$ax' at $k; sleep 1.25"; done
    measure "  slider on Overview, Claude Pro" "$ax" slide $overview 4;; esac
  "$ax" key 21 cmd; sleep 1.6; "$ax" at $e; sleep 1; measure "  slider on Alternatives, Copilot Pro+" "$ax" slide $other 4
  "$ax" at $d; sleep 1; measure "  slider on Alternatives, Claude Pro" "$ax" slide $other 4
  quit
done
launch now profiled; echo "=== profiles"
profile overview "$ax" slide $overview 4; "$ax" key 21 cmd; sleep 1.6; "$ax" at $e; sleep 1; profile copilot "$ax" slide $other 4; "$ax" at $d; sleep 1; profile claude "$ax" slide $other 4
"$ax" key 18 cmd; sleep 1.5; profile choose bash -c "for k in 1 2; do '$ax' at $a; sleep 0.9; '$ax' at $b; sleep 0.9; done"
quit; exit 0

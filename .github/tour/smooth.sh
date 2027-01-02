#!/bin/bash
# Temporary: how evenly do the animations run, and what holds them up?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
launch() { TRIAL="frames,$1" "$app/Contents/MacOS/AgentROI" --demo > "$out/$1.log" 2>&1 & pid=$!; export AX_PID=$pid; log="$out/$1.log"; sleep 4; "$ax" focus > /dev/null; sleep 0.5; }
quit() { kill $pid; wait $pid 2>/dev/null; }
measure() { kill -USR1 $pid; sleep 0.15; "${@:2}" > /dev/null; kill -USR1 $pid; sleep 0.15; echo "$1: $(grep -a FRAMES "$log" | tail -1 | sed 's/FRAMES //')"; }
# Where things are. The screen is only read here, because reading it makes the app slower.
launch places; "$ax" dump > "$out/overview.txt"; "$ax" key 21 cmd; sleep 1.5; "$ax" dump > "$out/alternatives.txt"; quit
bar() { grep -a "Slider.*Workload" "$out/$1.txt" | head -1 | sed -E 's/^ *Slider ([0-9]+),([0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/' | awk '{ print $1 + 12, $1 + $3 - 12, $2 + $4 / 2 }'; }
spot() { grep -aE "Button [0-9]+,[0-9]+ [0-9]+×[0-9]+ .*$2" "$out/$1.txt" | head -1 | sed -E 's/^ *Button ([0-9]+),([0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/' | awk '{ print $1 + 40, $2 + $4 / 2 }'; }
overview=$(bar overview); other=$(bar alternatives)
a=$(spot overview "Copilot Pro\+, ₹"); b=$(spot overview "Claude Pro, ₹"); c=$(spot overview "Today, ₹"); d=$(spot alternatives "Claude Pro, "); e=$(spot alternatives "Copilot Pro\+, ")
echo "sliders: $overview | $other; plans: $a | $b | $c; rows: $d | $e"
for trial in now bare sized n-merger; do
  launch $trial; echo "=== $trial"
  measure "  slider on Overview" "$ax" slide $overview 4
  case $trial in n-merger) quit; continue;; esac
  for k in "$a" "$b" "$c" "$a" "$b"; do measure "  choosing a plan" bash -c "'$ax' at $k; sleep 1.25"; done
  case $trial in now) (for i in 1 2 3; do for k in "$a" "$b"; do "$ax" at $k; sleep 1.2; done; done &); sample $pid 6 -file "$out/profile-choose.txt" > /dev/null 2>&1; sleep 1.5;; esac
  "$ax" key 21 cmd; sleep 1.6; measure "  slider on Alternatives" "$ax" slide $other 4
  for k in "$d" "$e"; do measure "  choosing a row" bash -c "'$ax' at $k; sleep 1"; done
  quit
done
for trial in now bare; do launch $trial; echo "=== changing screens: $trial"
  for round in first second; do for k in 19:usage 20:subscriptions 21:alternatives 23:market 22:settings 18:overview; do measure "  $round ${k#*:}" bash -c "'$ax' key ${k%:*} cmd; sleep 1"; done; done
  case $trial in now) for k in 18:overview 19:usage 20:subscriptions 21:alternatives 23:market 22:settings; do "$ax" key ${k%:*} cmd; sleep 1.5; measure "  scrolling ${k#*:}" "$ax" wheel; done
    (for i in 1 2 3; do for k in 19 22 18 21; do "$ax" key $k cmd; sleep 0.7; done; done > /dev/null &); sample $pid 8 -file "$out/profile-screens.txt" > /dev/null 2>&1; sleep 1;; esac
  quit
done; exit 0

#!/bin/bash
# Temporary: how evenly do the animations run, and what holds them up?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
launch() { TRIAL="frames,$1" "$app/Contents/MacOS/AgentROI" --demo > "$out/$1.log" 2>&1 & pid=$!; export AX_PID=$pid; log="$out/$1.log"; sleep 4; "$ax" focus > /dev/null; sleep 0.5; }
quit() { kill $pid; wait $pid 2>/dev/null; }
measure() { kill -USR1 $pid; sleep 0.15; "${@:2}" > /dev/null; kill -USR1 $pid; sleep 0.15; echo "$1: $(grep -a FRAMES "$log" | tail -1 | sed 's/FRAMES //')"; }
# Where the sliders are. The screen is only read here, because reading it makes the app slower.
launch places; bar() { "$ax" dump | grep -a "Slider.*Workload" | head -1 | sed -E 's/^ *Slider ([0-9]+),([0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/' | awk '{ print $1 + 12, $1 + $3 - 12, $2 + $4 / 2 }'; }
overview=$(bar); "$ax" key 21 cmd; sleep 1.5; other=$(bar); echo "sliders: overview $overview, alternatives $other"; quit
for trial in now sizing n-merger n-chart n-detail n-rows; do
  launch $trial; echo "=== $trial"
  case $trial in now|sizing|n-merger) measure "  overview" "$ax" slide $overview 4;; esac
  case $trial in n-merger) quit; continue;; esac
  "$ax" key 21 cmd; sleep 1.6; measure "  alternatives" "$ax" slide $other 4
  case $trial in now) ("$ax" slide $other 4 > /dev/null &); sleep 0.3; sample $pid 3 -file "$out/profile-slide.txt" > /dev/null 2>&1; sleep 1.2;; esac
  quit
done
for trial in screens screens,enter screens,sizing; do launch $trial; echo "=== changing screens: $trial"
  for round in first second; do for k in 19:usage 20:subscriptions 21:alternatives 23:market 22:settings 18:overview; do measure "  $round ${k#*:}" bash -c "'$ax' key ${k%:*} cmd; sleep 1"; done; done
  case $trial in screens) (for i in 1 2 3; do for k in 19 22 18 21; do "$ax" key $k cmd; sleep 0.7; done; done > /dev/null &); sample $pid 8 -file "$out/profile-screens.txt" > /dev/null 2>&1; sleep 1;; esac
  quit
done; exit 0

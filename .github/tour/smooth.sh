#!/bin/bash
# Temporary: how evenly do the animations run, and what holds them up?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
launch() { TRIAL=$1 "$app/Contents/MacOS/AgentROI" --demo > "$out/$1.log" 2>&1 & pid=$!; export AX_PID=$pid; log="$out/$1.log"; sleep 4; "$ax" focus > /dev/null; sleep 0.5; }
measure() { kill -USR1 $pid; sleep 0.15; "${@:2}" > /dev/null; kill -USR1 $pid; sleep 0.15; echo "$1: $(grep -a FRAMES "$log" | tail -1)"; }
# Where the sliders are. The screen is only read here, because reading it makes the app slower.
launch places; bar() { "$ax" dump | grep -a "Slider.*Workload" | head -1 | sed -E 's/^ *Slider ([0-9]+),([0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/' | awk '{ print $1 + 12, $1 + $3 - 12, $2 + $4 / 2 }'; }
overview=$(bar); "$ax" key 21 cmd; sleep 1.5; other=$(bar); echo "sliders: overview $overview, alternatives $other"; screencapture -x "$out/places.png"; kill $pid; wait $pid 2>/dev/null
for trial in now n-anim n-anim,n-merger n-anim,n-chart n-anim,n-detail n-anim,n-rows n-anim,n-eval; do
  launch $trial; echo "=== $trial"
  case $trial in now|n-anim|*merger) measure "  overview" "$ax" slide $overview 4;; esac
  case $trial in *merger) kill $pid; wait $pid 2>/dev/null; continue;; esac
  "$ax" key 21 cmd; sleep 1.6; measure "  alternatives" "$ax" slide $other 4
  case $trial in now|n-anim) ("$ax" slide $other 4 > /dev/null &); sleep 0.3; sample $pid 3 -file "$out/profile-$trial.txt" > /dev/null 2>&1; sleep 1.2;; esac
  kill $pid; wait $pid 2>/dev/null
done
launch screens; echo "=== first and second visit"
for round in first second; do for k in 19:usage 20:subscriptions 21:alternatives 23:market 22:settings 18:overview; do measure "  $round ${k#*:}" bash -c "'$ax' key ${k%:*} cmd; sleep 1.1"; done; done
kill $pid; exit 0

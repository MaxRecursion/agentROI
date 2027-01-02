#!/bin/bash
# Temporary: is the content as tall as its window, with sample data and after the first-start questions?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
one() {
  defaults delete com.agentroi.app 2>/dev/null; echo "=== $1 $2"; rm -rf "$RUNNER_TEMP/home/support"; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support"
  TRIAL=$1 "$app/Contents/MacOS/AgentROI" ${3:-} > "$out/$1-$2.log" 2>&1 & pid=$!; export AX_PID=$pid; sleep 3; "$ax" focus > /dev/null; sleep 0.3; screencapture -x "$out/$1-$2.png"
  if [ -z "${3:-}" ]; then echo "-- answers" >> "$out/$1-$2.log"; for step in Continue Continue Continue "See the answer"; do "$ax" press "$step" > /dev/null; sleep 0.5; done; sleep 1; screencapture -x "$out/$1-$2-after.png"; fi
  kill $pid; wait $pid 2>/dev/null; awk '$0 != last { print } { last = $0 }' "$out/$1-$2.log" | cut -c1-230 | head -22
}
for trial in w-now w-item w-plain w-always w-visible w-hide w-toggle; do one $trial sample --demo; one $trial first; done; exit 0

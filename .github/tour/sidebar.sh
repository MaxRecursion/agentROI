#!/bin/bash
# Temporary: which ingredient draws the white strip above the sidebar on macOS 26?
set -uo pipefail
out=$PWD/tour; mkdir -p "$out"
xcrun swiftc -parse-as-library .github/tour/side.swift -o "$RUNNER_TEMP/side" & xcrun swiftc .github/tour/ax.swift -o "$RUNNER_TEMP/ax" & wait
"$RUNNER_TEMP/ax" display
for side in plain late late-fade cover-late; do
  SIDE=$side "$RUNNER_TEMP/side" > /dev/null 2>&1 & pid=$!; sleep 3; export AX_PID=$pid
  "$RUNNER_TEMP/ax" focus; sleep 0.5; screencapture -x -o -l "$("$RUNNER_TEMP/ax" window)" "$out/side-$side.png"; "$RUNNER_TEMP/ax" colors "$out/side-$side.png" "$side"; kill $pid; wait $pid 2>/dev/null
done; exit 0

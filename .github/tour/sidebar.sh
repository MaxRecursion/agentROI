#!/bin/bash
# Temporary: which ingredient draws the white strip above the sidebar on macOS 26?
set -uo pipefail
out=$PWD/tour; mkdir -p "$out"
xcrun swiftc -parse-as-library .github/tour/control.swift -o "$RUNNER_TEMP/control" && xcrun swiftc .github/tour/ax.swift -o "$RUNNER_TEMP/ax" || exit 1
"$RUNNER_TEMP/ax" display
for side in plain inset behind detail inset-behind inset-behind-detail inset-behind-detail-soft inset-behind-detail-hide scheme; do
  SIDE=$side "$RUNNER_TEMP/control" > /dev/null 2>&1 & pid=$!; sleep 2.5
  [ $side = plain ] && AX_PID=$pid "$RUNNER_TEMP/ax" dump | grep -i textfield
  screencapture -x -o -l "$(AX_PID=$pid "$RUNNER_TEMP/ax" window)" "$out/side-$side.png"; kill $pid; wait $pid 2>/dev/null
done; exit 0

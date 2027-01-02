#!/bin/bash
# Temporary: which sidebar fits a small window?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude" AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support"; mkdir -p "$CLAUDE_CONFIG_DIR"
for trial in s-now s-none s-geo s-frame s-stack s-over; do
  defaults delete com.agentroi.app 2>/dev/null; echo "=== $trial"
  TRIAL=$trial,tree "$app/Contents/MacOS/AgentROI" --demo > "$out/$trial.log" 2>&1 & pid=$!; export AX_PID=$pid; sleep 3.5; "$ax" focus > /dev/null; sleep 0.3; screencapture -x "$out/$trial.png"
  kill $pid; wait $pid 2>/dev/null; grep "^root" "$out/$trial.log"; awk '/^--- /{ n = NR } { l[NR] = $0 } END { for (i = n; i <= NR; i++) print l[i] }' "$out/$trial.log" | grep -v "^root" | cut -c1-170 | head -26
done; exit 0

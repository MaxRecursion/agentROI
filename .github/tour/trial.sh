#!/bin/bash
# Temporary: is the content as big as its window after the very first start?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; app="$PWD/dist/Agent ROI.app"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; export AGENTROI_SUPPORT_DIR="$RUNNER_TEMP/home/support" CLAUDE_CONFIG_DIR="$RUNNER_TEMP/home/claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
for trial in plain size nothing plain,toggle size,toggle plain,nudge; do
  defaults delete com.agentroi.app 2>/dev/null; echo "=== $trial"
  TRIAL=$trial "$app/Contents/MacOS/AgentROI" --demo > "$out/$trial.log" 2>&1 & pid=$!; sleep 3.5; AX_PID=$pid "$ax" focus > /dev/null; sleep 0.3; screencapture -x "$out/$trial.png"; kill $pid; wait $pid 2>/dev/null
  awk '!s[$0]++' "$out/$trial.log" | cut -c1-260 | head -24
done
echo "=== closing the menu bar panel"
# The click test's own hands, cut down to its menu bar part
python3 - <<'P'
s = open(".github/click-test/main.swift").read()
head = s[:s.index("// MARK: The sample account")]; part = s[s.index('print("— Menu bar")'):s.index("// MARK: A real account")]
part = part.replace('clickMenuBar(); use("Settings"', 'clickMenuBar(); check("one click opens it again") { find("Open Agent ROI", "Button") != nil }; use("Settings"')
open(".github/tour/panel.swift", "w").write(head + 'start(["--demo"])\n' + part + 'try? FileManager.default.removeItem(at: home)\nprint("\\(passed) of \\(passed + failed.count)")\n')
P
mkdir -p "$RUNNER_TEMP/p" && cp .github/tour/panel.swift "$RUNNER_TEMP/p/main.swift" && xcrun swiftc "$RUNNER_TEMP/p/main.swift" -o "$RUNNER_TEMP/panel" || exit 1
for trial in m-none m-dismiss m-order m-close m-click m-late; do
  pkill -x AgentROI; echo "--- $trial"; TRIAL=$trial perl -e 'alarm 50; exec @ARGV' "$RUNNER_TEMP/panel" "$app" "$out/$trial" 2>&1 | grep -E "^(✓|✗|WINDOWS|[0-9]+ of)" | cut -c1-420
done; exit 0

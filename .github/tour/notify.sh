#!/bin/bash
# Temporary: does a copy of the app opened from Applications get permission for notifications, show one, and open at login?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; app="/Applications/Agent ROI.app"; running() { sleep 4; pgrep -fl "^/Applications/Agent ROI" || echo "NOT RUNNING"; "$ax" window 2>&1 | head -2; }
shot() { screencapture -x "$out/$1.png"; }
python3 .github/tour/notify.py; bash scripts/build-app.sh --install 2>&1 | tail -2
limited() { perl -e 'alarm shift; exec @ARGV' "$@"; }
says() { "$ax" dump 2>/dev/null | grep -iE "$1" | sed 's/^ *//' | cut -c1-170 | head -${2:-3}; }
# A Mac with Claude Code on it, and with the Notification Center that GitHub switches off
mkdir -p ~/.claude/projects; agent=com.apple.notificationcenterui
there() { pgrep -x NotificationCenter > /dev/null; }
launchctl print-disabled gui/$(id -u) | grep -i notification; ls /System/Library/LaunchAgents | grep -i notificationcenter
launchctl enable gui/$(id -u)/$agent
there || { launchctl load -w /System/Library/LaunchAgents/$agent.plist 2>&1 | head -2; sleep 2; }
there || { sudo launchctl asuser $(id -u) launchctl bootstrap gui/$(id -u) /System/Library/LaunchAgents/$agent.plist 2>&1 | head -2; sleep 2; }
there || { open /System/Library/CoreServices/NotificationCenter.app 2>&1 | head -2; sleep 3; }
there || { (/System/Library/CoreServices/NotificationCenter.app/Contents/MacOS/NotificationCenter > "$out/center.log" 2>&1 &); sleep 3; head -3 "$out/center.log"; }
there && echo "Notification Center runs" || echo "Notification Center can't be started"
open --stdout "$out/app.log" --stderr "$out/app.log" "$app"; sleep 5; unset AX_PID
for step in Continue Continue; do "$ax" press "$step"; sleep 1; done
"$ax" press "Claude limits" AXCheckBox; sleep 1; "$ax" press Continue; sleep 1; "$ax" press "See the answer"; sleep 2
"$ax" key 43 cmd; sleep 2; says "notifications|sidebar until"
"$ax" press "Allow notifications"; sleep 3; shot notify-1-asked
echo "=== who is on screen"; pgrep -lf "NotificationCenter|UserNotificationCenter|usernoted" | cut -c1-140
center=$(pgrep -x NotificationCenter | head -1)
[ -n "$center" ] && { AX_PID=$center "$ax" tree Allow | cut -c1-260 | head -40; sleep 2; }
shot notify-2-allowed; says "notifications|sidebar until|Sent by your Mac"
echo "=== a limit at 93%"
settings=~/.claude/settings.json; cat $settings | head -12
command=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.claude/settings.json')))['statusLine']['command'])"); now=$(date +%s)
echo "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":93,\"resets_at\":$((now+5000))},\"seven_day\":{\"used_percentage\":41,\"resets_at\":$((now+200000))}}}" | sh -c "$command"
AX_PID=$center "$ax" tree Close | grep -A1 perform | head -2; sleep 1.5; "$ax" key 15 cmd
for i in $(seq 1 60); do AX_PID=$center "$ax" tree Nothing | grep -a "NotificationCenter" | grep -ai "claude\|limit" | cut -c1-260 | grep . && break; sleep 0.25; done; shot notify-3-banner; says "new alert" 1; echo "=== what the app was told"; cat "$out/app.log" | cut -c1-300 | head -20
defaults read com.apple.ncprefs 2>/dev/null | grep -iE -A12 "agentroi" | head -20; defaults read com.apple.ncprefs dnd_mirrored 2>&1 | head -2; defaults read com.apple.ncprefs dnd_screen_locked 2>&1 | head -1
# With the app in the background, as when someone works in another app
osascript -e 'tell application "Finder" to activate'; sleep 1; command=$(python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.claude/settings.json')))['statusLine']['command'])"); now=$(date +%s)
echo "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":94,\"resets_at\":$((now+5000))},\"seven_day\":{\"used_percentage\":91,\"resets_at\":$((now+200000))}}}" | sh -c "$command"
for i in $(seq 1 110); do [ "$(grep -c 'SETTINGS' "$out/app.log")" -ge 2 ] && { echo "second alert after about $((i / 2)) s"; break; }; sleep 0.5; done; for i in $(seq 1 10); do AX_PID=$center "$ax" tree Nothing | grep -a "NotificationCenter" | grep -ai "claude\|limit" | cut -c1-260 | grep . && break; sleep 0.5; done; shot notify-3-background; tail -8 "$out/app.log" | cut -c1-300
# Pressing the banner should bring the app to the front on the right screen
"$ax" key 13 cmd; sleep 1
[ -n "$center" ] && { AX_PID=$center "$ax" banner "limit" | head -3; sleep 2.5; "$ax" front; says "Heading" 3; shot notify-3-pressed; "$ax" key 43 cmd; sleep 1; }
echo "=== opens at login"; "$ax" press "Open at login" AXCheckBox; sleep 1.5; shot notify-4-login; says "login|approval|permitted|couldn|error" 6; "$ax" dump | tail -4 | cut -c1-200
limited 15 sudo sfltool dumpbtm 2>/dev/null | grep -iE -A8 "agent ?roi" | head -14
says "Open at login" 2; limited 40 log show --last 40s --predicate '(process == "AgentROI" AND subsystem CONTAINS "SMAppService") OR (subsystem == "com.apple.UserNotifications" AND eventMessage CONTAINS "agentroi")' --style compact 2>/dev/null | cut -c1-230 | tail -14
osascript -e 'quit app "Agent ROI"'; exit 0

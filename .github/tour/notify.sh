#!/bin/bash
# Temporary: does a copy of the app opened from Applications get permission for notifications, show one, and open at login?
set -uo pipefail
ax="$RUNNER_TEMP/ax"; out=$PWD/tour; mkdir -p "$out"; xcrun swiftc .github/tour/ax.swift -o "$ax" || exit 1
"$ax" display; app="/Applications/Agent ROI.app"; running() { sleep 4; pgrep -fl "^/Applications/Agent ROI" || echo "NOT RUNNING"; "$ax" window 2>&1 | head -2; }
shot() { screencapture -x "$out/$1.png"; }
echo "=== the setup script"
bash scripts/setup.sh 2>&1 | tail -14; running
echo "=== the setup script again, while the app is open"
bash scripts/setup.sh 2>&1 | tail -9; running
echo "=== the ready-built copy, marked as a download"
mkdir -p ~/Downloads; ditto -c -k --keepParent "$app" ~/Downloads/"Agent ROI.zip"; xattr -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;" ~/Downloads/"Agent ROI.zip"
cat scripts/setup.sh | bash -s -- --ready-built 2>&1 | tail -7; running; xattr -l "$app" | head -3; shot setup
osascript -e 'quit app "Agent ROI"'; sleep 2
limited() { perl -e 'alarm shift; exec @ARGV' "$@"; }
says() { "$ax" dump 2>/dev/null | grep -iE "$1" | sed 's/^ *//' | cut -c1-170 | head -${2:-3}; }
# A Mac with Claude Code on it, and with the Notification Center that GitHub switches off
mkdir -p ~/.claude/projects; agent=com.apple.notificationcenterui
launchctl enable gui/$(id -u)/$agent; launchctl bootstrap gui/$(id -u) /System/Library/LaunchAgents/$agent.plist 2>&1 | head -2; launchctl kickstart gui/$(id -u)/$agent 2>&1 | head -2; sleep 3
open "$app"; sleep 5; unset AX_PID
for step in Continue Continue; do "$ax" press "$step"; sleep 1; done
"$ax" press "Claude limits"; sleep 1; "$ax" press Continue; sleep 1; "$ax" press "See the answer"; sleep 2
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
"$ax" key 15 cmd; for i in 1 2 3 4 5 6 7 8; do sleep 5; says "new alert" 1 | grep . && break; done; sleep 1; shot notify-3-banner
[ -n "$center" ] && AX_PID=$center "$ax" dump | cut -c1-200 | head -20
echo "=== opens at login"; "$ax" press "Open at login"; sleep 1; shot notify-4-login; says "login|approval|permitted|couldn|error" 6; "$ax" dump | tail -4 | cut -c1-200
limited 15 sudo sfltool dumpbtm 2>/dev/null | grep -iE -A8 "agent ?roi" | head -14
limited 25 log show --last 2m --predicate 'process == "AgentROI" OR (subsystem == "com.apple.UserNotifications" AND eventMessage CONTAINS "agentroi")' --style compact 2>/dev/null | grep -iE "notif|authori|SMApp|login" | cut -c1-220 | tail -14
osascript -e 'quit app "Agent ROI"'; exit 0

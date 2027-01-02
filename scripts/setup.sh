#!/bin/bash
# Sets up Agent ROI on this Mac: gets the code, builds the app, puts it in Applications and opens it.
# Run it again whenever you want the newest version.
#
#   bash setup.sh                 builds the app. Needs Xcode 16 or later, free in the App Store.
#   bash setup.sh --ready-built   installs the ready-built "Agent ROI.zip" from your Downloads folder instead.
#
# It touches two things: the folder ~/AgentROI and the app in Applications. It never asks for a password.
set -euo pipefail

repo=https://github.com/MaxRecursion/agentROI.git
branch=claude/elegant-goodall-a0is7j
name="Agent ROI"

step() { printf '\n%s\n' "$1"; }
stop() { printf '\n✗ %s\n' "$1" >&2; exit 1; }

# The developer folder of an Xcode that is new enough, also when only the command line tools are selected.
xcode() {
  local at major
  for at in "$(xcode-select -p 2>/dev/null || true)" /Applications/Xcode*.app/Contents/Developer; do
    case "$at" in *.app/Contents/Developer) ;; *) continue ;; esac
    [ -d "$at" ] || continue
    major=$(DEVELOPER_DIR="$at" xcrun --sdk macosx --show-sdk-version 2>/dev/null | cut -d. -f1) || major=0
    if [ "${major:-0}" -ge 15 ] 2>/dev/null; then echo "$at"; return 0; fi
  done
}

# The newest ready-built copy in Downloads. Other files with a similar name, such as the source code, are passed over.
ready_built() {
  local at listing
  { ls -td "$HOME/Downloads/"Agent*ROI*.zip "$HOME/Downloads/"Agent*ROI*.app 2>/dev/null || true; } | while IFS= read -r at; do
    case "$at" in
      *.zip) listing=$(unzip -l "$at" 2>/dev/null || true)
             case "$listing" in *"$name.app/Contents/MacOS/AgentROI"*) echo "$at"; break ;; esac ;;
      *) if [ -x "$at/Contents/MacOS/AgentROI" ]; then echo "$at"; break; fi ;;
    esac
  done
}

build() {
  local folder="$HOME/AgentROI"
  export DEVELOPER_DIR="$1"
  xcrun swift --version >/dev/null 2>&1 || stop "Xcode isn't ready yet. Open it once, accept its terms and let it finish, then run this again."
  git ls-remote "$repo" HEAD >/dev/null 2>&1 || stop "GitHub can't be reached. Check your internet connection, then run this again."
  # Once the pull request is merged, the app lives on main.
  git ls-remote --exit-code --heads "$repo" "$branch" >/dev/null 2>&1 || branch=main

  step "1 of 2  Getting the code…"
  # Another copy of the code, or anything else with that name, stays as it is.
  if [ -e "$folder" ] && [ "$(git -C "$folder" branch --show-current 2>/dev/null || true)" != "$branch" ]; then folder="$HOME/AgentROI-app"; fi
  if [ ! -e "$folder" ]; then git clone -q --branch "$branch" "$repo" "$folder"
  elif [ "$(git -C "$folder" branch --show-current 2>/dev/null || true)" = "$branch" ]; then
    git -C "$folder" pull -q --ff-only origin "$branch" || stop "The code in $folder was changed, so it can't be updated. Rename that folder, then run this again."
  else stop "There is something else in $folder. Rename it, then run this again."; fi
  echo "✓ The code is in $folder"

  step "2 of 2  Building and installing. The first time takes a few minutes…"
  bash "$folder/scripts/build-app.sh" --install --run
}

install_ready_built() {
  local from="$1" unpacked app="/Applications/$name.app"
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || stop "The ready-built copy is for Macs with Apple silicon. Install Xcode, then run this again to build your own."
  step "Installing the ready-built copy from ${from}…"
  unpacked=$(mktemp -d)
  # It has no paid Apple certificate, so macOS would block the first start. Running this script is your OK, hence --noqtn.
  case "$from" in *.zip) ditto -x -k --noqtn "$from" "$unpacked" ;; *) ditto --noqtn "$from" "$unpacked/$name.app" ;; esac
  codesign --verify --strict "$unpacked/$name.app" || stop "That copy is damaged. Download it again, then run this again."
  if pgrep -x AgentROI >/dev/null; then
    osascript -e 'tell application id "com.agentroi.app" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5; do if pgrep -x AgentROI >/dev/null; then sleep 1; fi; done
    if pgrep -x AgentROI >/dev/null; then stop "Agent ROI is still open. Quit it from its menu bar icon, then run this again."; fi
  fi
  { rm -rf "$app" && ditto "$unpacked/$name.app" "$app"; } || stop "macOS didn't let Terminal change Applications. Allow Terminal in System Settings > Privacy & Security > App Management, then run this again."
  rm -rf "$unpacked"
  open "$app"
}

main() {
  local developer="" copy=""
  case "${1:-}" in ""|--ready-built) ;; *) stop "Unknown option $1. The only one is --ready-built." ;; esac
  [ "$(uname)" = Darwin ] || stop "This runs on a Mac."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || stop "Agent ROI needs macOS 15 or later. This Mac has $(sw_vers -productVersion)."

  if [ "${1:-}" != --ready-built ]; then developer=$(xcode); fi
  local newer="run this again"
  if [ -n "$developer" ]; then build "$developer"
  else
    copy=$(ready_built)
    if [ -z "$copy" ] && [ "${1:-}" = --ready-built ]; then stop "There is no ready-built \"$name.zip\" in Downloads."; fi
    [ -n "$copy" ] || stop "Do one of these, then run this again:
  • Install Xcode 16 or later from the App Store (free) and open it once.
  • Or save the ready-built \"$name.zip\" in your Downloads folder."
    install_ready_built "$copy"; newer="save it in Downloads and run this again"
  fi
  step "✓ Agent ROI is installed and open. It stays in the menu bar when you close its window.
  For a newer version, $newer.
  To remove it, quit it and delete the app from Applications."
}

# In one piece and without input, so it also works as: curl … | bash
main "$@" </dev/null

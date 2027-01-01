#!/bin/bash
# Builds "dist/Agent ROI.app" for this Mac.
#   bash scripts/build-app.sh             build and sign
#   bash scripts/build-app.sh --install   also copy it to /Applications
#   bash scripts/build-app.sh --run       also open it
# Signing is ad hoc. To use your own certificate: SIGN_IDENTITY="Apple Development: …" bash scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "✗ $1" >&2; exit 1; }

install=no; run=no
for option in "$@"; do
  case $option in --install) install=yes ;; --run) run=yes ;; *) fail "Unknown option $option. Use --install or --run." ;; esac
done

[ "$(uname)" = Darwin ] || fail "This runs on a Mac."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || fail "Agent ROI needs macOS 15 or later."

# SwiftData's macros come with Xcode, not with the command line tools. Use Xcode here without changing the system setting.
case "${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}" in
  *.app/*) ;;
  *) for xcode in /Applications/Xcode*.app; do [ -d "$xcode" ] && export DEVELOPER_DIR="$xcode/Contents/Developer"; done ;;
esac
case "${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}" in
  *.app/*) ;;
  *) fail "Xcode is missing. Install it from the App Store, open it once, then run this again." ;;
esac
[ "$(xcrun --sdk macosx --show-sdk-version | cut -d. -f1)" -ge 15 ] || fail "Update Xcode to version 16 or later."

echo "Building…"
xcrun swift build -c release --product AgentROI
xcrun swift build -c release --product agentroi-statusline
built=$(xcrun swift build -c release --show-bin-path)

app="dist/Agent ROI.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$built/AgentROI" "$app/Contents/MacOS/"
cp "$built/agentroi-statusline" "$app/Contents/Helpers/"
cp Resources/Info.plist "$app/Contents/"
iconutil -c icns Resources/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
# Files from a download or a synced folder carry attributes that codesign refuses.
xattr -cr "$app"

identity="${SIGN_IDENTITY:--}"
codesign --force --sign "$identity" "$app/Contents/Helpers/agentroi-statusline"
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "✓ Built $app"

if [ $install = yes ]; then
  if pgrep -x AgentROI >/dev/null; then
    osascript -e 'tell application id "com.agentroi.app" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5; do if pgrep -x AgentROI >/dev/null; then sleep 1; fi; done
    if pgrep -x AgentROI >/dev/null; then fail "Agent ROI is still open. Quit it from its menu bar icon, then run this again."; fi
  fi
  rm -rf "/Applications/Agent ROI.app"
  ditto "$app" "/Applications/Agent ROI.app"
  app="/Applications/Agent ROI.app"
  echo "✓ Installed in /Applications"
fi
if [ $run = yes ]; then open "$app"; fi

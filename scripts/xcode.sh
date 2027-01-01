# Shared by the other scripts: checks this Mac and finds Xcode.
fail() { echo "✗ $1" >&2; exit 1; }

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

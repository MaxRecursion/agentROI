#!/bin/bash
# Runs every test. The ones that drive the app get a temporary home, so they never touch your own data.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/xcode.sh

home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export AGENTROI_SUPPORT_DIR="$home/support" CLAUDE_CONFIG_DIR="$home/claude"
xcrun swift test "$@"

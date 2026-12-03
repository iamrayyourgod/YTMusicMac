#!/usr/bin/env bash
# Build, install into /Applications, and relaunch.
# Media keys / Now Playing and the login item only behave correctly for a
# bundle living in a stable location, so day-to-day use should run from here.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_APP="$ROOT_DIR/dist/YTMusic.app"
TARGET_APP="/Applications/YTMusic.app"

"$ROOT_DIR/Scripts/build_app.sh"

echo "==> Quitting any running copy..."
osascript -e 'tell application id "com.local.ytmusic.desktop" to quit' >/dev/null 2>&1 || true
sleep 1

echo "==> Installing to $TARGET_APP"
rm -rf "$TARGET_APP"
ditto "$DIST_APP" "$TARGET_APP"
codesign --force --deep --sign - "$TARGET_APP"
codesign --verify --deep --strict "$TARGET_APP"

echo "==> Launching"
open "$TARGET_APP"
echo "Installed: $TARGET_APP"

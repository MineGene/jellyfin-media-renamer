#!/usr/bin/env bash
# Builds build/Jellyfin Media Renamer.app (arm64, ad-hoc signed, sandboxed).
# Usage: scripts/bundle.sh [version] [build-number]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-0.0.0}"
BUILD="${2:-0}"
APP="build/Jellyfin Media Renamer.app"

swift build -c release --arch arm64 -Xswiftc -warnings-as-errors
BIN="$(swift build -c release --arch arm64 --show-bin-path)/JellyfinMediaRenamer"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/JellyfinMediaRenamer"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" App/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"

codesign --force --sign - --options runtime \
    --entitlements App/JellyfinMediaRenamer.entitlements "$APP"
codesign --verify --strict --verbose=2 "$APP"
codesign -d --entitlements - "$APP" | grep -q com.apple.security.app-sandbox
echo "Built $APP ($VERSION, build $BUILD)"

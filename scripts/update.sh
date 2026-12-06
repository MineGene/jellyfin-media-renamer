#!/usr/bin/env bash
# Installs the latest release into /Applications. Run on the Mac that uses the app.
# gh downloads are not quarantined; xattr below covers browser downloads too.
set -euo pipefail
TMP="$(mktemp -d)"
gh release download --repo MineGene/jellyfin-media-renamer --pattern '*.zip' --dir "$TMP"
ditto -x -k "$TMP"/*.zip "$TMP/app"
osascript -e 'quit app "Jellyfin Media Renamer"' 2>/dev/null || true
rm -rf "/Applications/Jellyfin Media Renamer.app"
mv "$TMP/app/Jellyfin Media Renamer.app" /Applications/
xattr -dr com.apple.quarantine "/Applications/Jellyfin Media Renamer.app" 2>/dev/null || true
rm -rf "$TMP"
open "/Applications/Jellyfin Media Renamer.app"

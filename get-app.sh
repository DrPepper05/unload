#!/bin/bash
# One-line install of the Unload Mac app (free, by Maquette · https://maquette.ro):
#   curl -fsSL https://raw.githubusercontent.com/DrPepper05/unload/main/get-app.sh | bash
# Downloads the latest release from GitHub into /Applications (or ~/Applications) and opens it.
set -euo pipefail
[ "$(uname)" = "Darwin" ] || { echo "Unload only runs on macOS."; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || { echo "Unload needs macOS 14 (Sonoma) or newer. This Mac has $(sw_vers -productVersion)."; exit 1; }

URL="https://github.com/DrPepper05/unload/releases/latest/download/Unload-macos-app.zip"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo "Downloading Unload…"
curl -fsSL "$URL" -o "$TMP/Unload.zip"
ditto -xk "$TMP/Unload.zip" "$TMP"

DEST=/Applications
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
pkill -x Unload 2>/dev/null || true
rm -rf "$DEST/Unload.app"
ditto "$TMP/Unload.app" "$DEST/Unload.app"
echo "✓ Unload is in $DEST. Opening it…"
open "$DEST/Unload.app"

#!/bin/bash
# One-line install of Unload (free, by Maquette · https://maquette.ro):
#   curl -fsSL https://raw.githubusercontent.com/DrPepper05/unload/main/get.sh | bash
# Downloads the latest release from GitHub and runs its install.sh. Read it first if you like:
# it changes nothing outside the folder where it puts the `unload` command.
set -euo pipefail
URL="https://github.com/DrPepper05/unload/releases/latest/download/unload-macos.zip"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo "Downloading Unload…"
curl -fsSL "$URL" -o "$TMP/unload-macos.zip"
ditto -xk "$TMP/unload-macos.zip" "$TMP"
bash "$TMP/unload/install.sh"

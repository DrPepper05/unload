#!/bin/bash
# Builds the zip to share. It always unpacks to a folder named "unload", so the install line never changes:
#   bash ~/Downloads/unload/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep 'static let version' Sources/UnloadCore/Model.swift | cut -d'"' -f2)

swift build -c release --arch arm64 --arch x86_64
BIN=".build/apple/Products/Release/unload"

STAGE="dist/stage"
rm -rf "$STAGE" "dist/unload-macos.zip"
mkdir -p "$STAGE/unload"
cp "$BIN" "$STAGE/unload/unload"
cp scripts/install.sh "$STAGE/unload/install.sh"
cp scripts/README.txt "$STAGE/unload/README.txt"
chmod 755 "$STAGE/unload/unload" "$STAGE/unload/install.sh"
(cd "$STAGE" && zip -qry "../unload-macos.zip" unload)
rm -rf "$STAGE"

echo "Built dist/unload-macos.zip (version $VERSION)"
lipo -info "$BIN"

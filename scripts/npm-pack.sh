#!/bin/bash
# Builds the npm package (dist/unload-mac-<version>.tgz). Publishing is a separate, manual step:
#   cd dist/npm && npm publish
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep 'static let version' Sources/UnloadCore/Model.swift | cut -d'"' -f2)
swift build -c release --arch arm64 --arch x86_64
rm -rf dist/npm && mkdir -p dist/npm/bin
cp .build/apple/Products/Release/unload dist/npm/bin/unload
chmod 755 dist/npm/bin/unload
cp npm/README.md dist/npm/README.md
sed "s/@VERSION@/$VERSION/" npm/package.json.in > dist/npm/package.json
(cd dist/npm && npm pack --pack-destination .. >/dev/null)
echo "Built dist/unload-mac-$VERSION.tgz"

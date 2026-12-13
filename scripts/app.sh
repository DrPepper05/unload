#!/bin/bash
# Builds dist/Unload.app (universal, ad-hoc signed) and dist/Unload-macos-app.zip.
# Not notarized: first launch needs right-click → Open (or the Developer ID, later).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep 'static let version' Sources/UnloadCore/Model.swift | cut -d'"' -f2)
swift build -c release --arch arm64 --arch x86_64 --product UnloadApp
BIN=".build/apple/Products/Release/UnloadApp"

APP="dist/Unload.app"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Fonts"
cp "$BIN" "$APP/Contents/MacOS/Unload"
cp App/Fonts/*.ttf App/Fonts/OFL-fonts.txt "$APP/Contents/Resources/Fonts/"
sed "s/@VERSION@/$VERSION/g" App/Info.plist > "$APP/Contents/Info.plist"

# Icon: rendered by the app itself, then scaled into an .icns.
ICONSET=$(mktemp -d)/AppIcon.iconset && mkdir -p "$ICONSET"
"$BIN" --icon "$ICONSET/icon_512x512@2x.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); [ $d -le 1024 ] && sips -z $d $d "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP"
rm -f dist/Unload-macos-app.zip
(cd dist && ditto -c -k --keepParent Unload.app Unload-macos-app.zip)
echo "Built $APP and dist/Unload-macos-app.zip (version $VERSION)"

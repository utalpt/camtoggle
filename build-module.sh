#!/data/data/com.termux/files/usr/bin/bash
# Builds the flashable manager zip: module/ + the tiles app.
# Usage: bash build-module.sh [tiles.apk]   (default: tiles/camtoggle-tiles.apk - build it first with tiles/build.sh)
# Output: out/camtoggle-manager_<version>.zip     Needs: zip
set -e
cd "$(dirname "$0")"
APK=${1:-tiles/camtoggle-tiles.apk}
[ -f "$APK" ] || { echo "! no tiles app at $APK - run: bash tiles/build.sh <versionCode>"; exit 1; }
command -v zip >/dev/null || { echo "! zip missing: pkg install zip"; exit 1; }
VER=$(sed -n 's/^version=//p' module/module.prop | tr -d '\r')
rm -rf out/stage; mkdir -p out/stage
cp -a module/. out/stage/
cp "$APK" out/stage/tiles.apk
[ "$APK" = tiles/camtoggle-tiles.apk ] && tr -d '\r\n ' < tiles/version.txt > out/stage/tiles.ver
OUT=out/camtoggle-manager_$VER.zip; rm -f "$OUT"
(cd out/stage && zip -qr9 "../${OUT#out/}" .)
rm -rf out/stage
echo "- OK: $(pwd)/$OUT"

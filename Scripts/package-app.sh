#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="DuoBrowser"
APP_DIR="dist/${APP_NAME}.app"

if [ ! -x "$APP_DIR/Contents/MacOS/$APP_NAME" ]; then
    echo "Missing app bundle: $APP_DIR. Run ./Scripts/build-app.sh first." >&2
    exit 1
fi

VERSION="$(cat dist/version.txt 2>/dev/null || echo 1.0.0)"
ZIP="dist/${APP_NAME}-${VERSION}.zip"
DMG="dist/${APP_NAME}-${VERSION}.dmg"

rm -f "$ZIP" "$DMG"
ditto -c -k --keepParent "$APP_DIR" "$ZIP"

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP_DIR" "$STAGING/${APP_NAME}.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Duo Browser" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null

echo "Packaged $ZIP"
echo "Packaged $DMG"

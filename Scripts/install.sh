#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
DEST_DIR="${DEST_DIR:-/Applications}"
APP_NAME="DuoBrowser"
SOURCE="dist/${APP_NAME}.app"
DEST="${DEST_DIR}/${APP_NAME}.app"

if [ ! -x "$SOURCE/Contents/MacOS/$APP_NAME" ]; then
    ./Scripts/build-app.sh "$CONFIG"
fi

if [ ! -w "$DEST_DIR" ]; then
    echo "Cannot write to $DEST_DIR." >&2
    echo "Run with DEST_DIR=~/Applications $0" >&2
    exit 1
fi

osascript -e 'tell application id "com.duobrowser.app" to quit' >/dev/null 2>&1 || true

rm -rf "$DEST"
cp -R "$SOURCE" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

if command -v codesign >/dev/null 2>&1; then
    codesign --verify --deep --strict "$DEST"
fi

echo "Installed $DEST"
echo "Open it with: open \"$DEST\""

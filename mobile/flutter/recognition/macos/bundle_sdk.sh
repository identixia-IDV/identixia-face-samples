#!/bin/bash
# Copy the desktop mobile library and this Mac's models into a built Flutter app.
set -euo pipefail
APP="${1:?built .app}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/identixia"
cp "$ROOT/macos/sdk/libidentixia_face.dylib" "$APP/Contents/Frameworks/libidentixia_face.dylib"
rm -rf "$APP/Contents/Resources/identixia/models"
cp -R "$ROOT/macos/models" "$APP/Contents/Resources/identixia/models"
codesign --force --sign - "$APP/Contents/Frameworks/libidentixia_face.dylib"
codesign --force --deep --sign - "$APP"

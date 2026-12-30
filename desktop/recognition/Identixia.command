#!/bin/sh
cd "$(dirname "$0")"
if [ -d Identixia.app ]; then
  open Identixia.app
  exit 0
fi
APP=$(ls -d macos/build/Build/Products/Release/*.app 2>/dev/null | head -1)
if [ -n "$APP" ]; then
  open "$APP"
  exit 0
fi
if [ -d macos ] && command -v xcodebuild >/dev/null 2>&1; then
  (cd macos && xcodebuild -project Identixia.xcodeproj -scheme Identixia -configuration Release -derivedDataPath build -quiet) || exit 1
  APP=$(ls -d macos/build/Build/Products/Release/*.app 2>/dev/null | head -1)
  if [ -n "$APP" ]; then
    rm -rf Identixia.app
    cp -R "$APP" Identixia.app
    open Identixia.app
    exit 0
  fi
fi
echo "This desktop product opens Identixia.app. Build the macOS app in macos/ first." >&2
exit 1

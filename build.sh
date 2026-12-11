#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="任务喵.app"
BIN="PetTodo"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web"

cp native/Info.plist "$APP/Contents/Info.plist"
cp native/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$APP/Contents/Resources/web"
mkdir -p "$APP/Contents/Resources/web"
cp -R web/. "$APP/Contents/Resources/web/"

swiftc -O -target arm64-apple-macos13.0 \
  -o "$APP/Contents/MacOS/$BIN" \
  native/main.swift \
  -framework Cocoa -framework WebKit -framework QuartzCore

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "built: $(pwd)/$APP"

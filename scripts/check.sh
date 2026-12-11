#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

bash -n build.sh
bash -n scripts/check.sh
./build.sh

bundle='dist/任务喵.app/Contents'
source_dir='apps/macos'
plutil -lint "$bundle/Info.plist"
cmp "$source_dir/Info.plist" "$bundle/Info.plist"
executable=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$bundle/Info.plist")
lipo "$bundle/MacOS/$executable" -verify_arch arm64
diff -qr "$source_dir/Resources" "$bundle/Resources"
codesign --verify --deep --strict 'dist/任务喵.app'
printf 'PASS: macOS app bundle, arm64 executable, packaged resources, and signature\n'

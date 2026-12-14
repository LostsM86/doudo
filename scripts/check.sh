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
lipo "$bundle/MacOS/$executable" -verify_arch arm64 x86_64
cmp "$source_dir/Resources/AppIcon.icns" "$bundle/Resources/AppIcon.icns"
diff -qr apps/shared/web "$bundle/Resources/web"
codesign --verify --deep --strict 'dist/任务喵.app'
printf 'PASS: macOS app bundle, universal executable, packaged resources, and signature\n'

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

SOURCE="$PWD/apps/macos"
DIST="$PWD/dist"
APP="$DIST/任务喵.app"
BIN="PetTodo"
LOCK="$DIST/.build-lock"
STAGE=""

mkdir -p "$DIST"
if ! mkdir "$LOCK"; then
  printf 'Cannot acquire the build lock: %s\n' "$LOCK" >&2
  exit 1
fi

cleanup() {
  if [[ -n "$STAGE" ]]; then
    if [[ -e "$STAGE/previous.app" && ! -e "$APP" ]]; then
      if ! mv "$STAGE/previous.app" "$APP"; then
        printf 'Previous app is kept at %s/previous.app\n' "$STAGE" >&2
        rmdir "$LOCK"
        return 1
      fi
    fi
    rm -r -- "$STAGE"
  fi
  rmdir "$LOCK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

STAGE=$(mktemp -d "$DIST/.build.XXXXXX")
BUNDLE="$STAGE/任务喵.app"
mkdir -p "$BUNDLE/Contents/MacOS"
cp "$SOURCE/Info.plist" "$BUNDLE/Contents/Info.plist"
ditto "$SOURCE/Resources" "$BUNDLE/Contents/Resources"
ditto "$PWD/apps/shared/web" "$BUNDLE/Contents/Resources/web"

for arch in arm64 x86_64; do
  swiftc -O -target "${arch}-apple-macos13.0" \
    -o "$STAGE/PetTodo-$arch" \
    "$SOURCE/Sources/main.swift" \
    -framework Cocoa -framework WebKit -framework QuartzCore
done
lipo -create "$STAGE/PetTodo-arm64" "$STAGE/PetTodo-x86_64" -output "$BUNDLE/Contents/MacOS/$BIN"

codesign --force --sign - "$BUNDLE"
if [[ -e "$APP" ]]; then
  mv "$APP" "$STAGE/previous.app"
fi
mv "$BUNDLE" "$APP"
printf 'built: %s\n' "$APP"

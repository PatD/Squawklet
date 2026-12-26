#!/bin/bash
# Builds dist/Squawklet.app. Needs only Apple's command line tools (xcode-select --install).
# UNIVERSAL=1 builds for both Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${VERSION:-1.0.0}"
app=dist/Squawklet.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

if [ "${UNIVERSAL:-0}" = 1 ]; then
  parts=()
  for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx14.0"
    parts+=("$(swift build -c release --triple "$arch-apple-macosx14.0" --show-bin-path)/Squawklet")
  done
  lipo -create "${parts[@]}" -output "$app/Contents/MacOS/Squawklet"
else
  swift build -c release
  cp "$(swift build -c release --show-bin-path)/Squawklet" "$app/Contents/MacOS/Squawklet"
fi

cp -R Resources/Data Resources/Fonts Resources/AppIcon.icns "$app/Contents/Resources/"
sed "s/__VERSION__/$version/" Resources/Info.plist > "$app/Contents/Info.plist"
# The symbols would otherwise name the folder it was built in, and with it the person who built it.
strip -S -x "$app/Contents/MacOS/Squawklet"
# The hardened runtime keeps other programs from loading code into this one to borrow its permissions.
codesign --force --sign - --identifier io.github.squawklet --options runtime \
  --entitlements Resources/Squawklet.entitlements "$app"
echo "Built $app"

#!/bin/bash
# Builds dist/Swift.app (plus a .zip and .dmg) from the Swift package.
# Needs macOS with Xcode or the Command Line Tools. Set UNIVERSAL=1 for an Intel + Apple silicon build (needs Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."

flags=(-c release)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  flags+=(--arch arm64 --arch x86_64)
fi

swift build "${flags[@]}" --product SwiftCleaner
binary="$(swift build "${flags[@]}" --show-bin-path)/SwiftCleaner"

app="dist/Swift.app"
rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Swift"
cp Resources/Info.plist "$app/Contents/Info.plist"

# App icon: turn the 1024px PNG into an .icns with every size macOS wants.
iconset="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Resources/AppIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size * 2))" "$((size * 2))" Resources/AppIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

# Ad-hoc signature so the app runs on Apple silicon. It is not notarized.
codesign --force --sign - "$app"
codesign --verify --strict "$app"

ditto -c -k --keepParent "$app" dist/Swift.zip

staging="$(mktemp -d)"
cp -R "$app" "$staging/"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname Swift -srcfolder "$staging" -ov -format UDZO dist/Swift.dmg

echo "Built $app"
lipo -archs "$app/Contents/MacOS/Swift"

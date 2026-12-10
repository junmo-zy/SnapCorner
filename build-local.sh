#!/bin/bash
# Build a universal app using the macOS Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
signer=$(./configure-signing.sh)
mkdir -p build/local
stage=$(mktemp -d build/local/stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/SnapCorner.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# SDK 26 also targets Intel and uses the SwiftUI state wrapper included with the CLT.
sdk=${SNIPLITE_SDK:-$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null || xcrun --show-sdk-path)}
sources=()
while IFS= read -r -d '' source; do sources+=("$source"); done < <(find SnapCorner -name '*.swift' -print0)
for arch in arm64 x86_64; do
    xcrun swiftc -sdk "$sdk" -O -whole-module-optimization -swift-version 5 \
        -target "$arch-apple-macos14.0" -module-name SnapCorner \
        "${sources[@]}" -o "$stage/SnapCorner-$arch"
done
xcrun lipo -create "$stage/SnapCorner-arm64" "$stage/SnapCorner-x86_64" -output "$app/Contents/MacOS/SnapCorner"
cp SnapCorner/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string com.sniplite.mac "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string SnapCorner "$app/Contents/Info.plist"
plutil -replace CFBundleDevelopmentRegion -string en "$app/Contents/Info.plist"
icons=SnapCorner/Resources/Assets.xcassets/AppIcon.appiconset
mkdir "$stage/AppIcon.iconset"
cp "$icons"/icon_*x*.png "$stage/AppIcon.iconset/"
cp "$icons/icon_1024.png" "$stage/AppIcon.iconset/icon_512x512@2x.png"
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
codesign --force --sign "$signer" --options runtime --timestamp=none "$app"
codesign --verify --strict --all-architectures \
    -R="identifier \"com.sniplite.mac\" and certificate leaf = H\"$signer\"" "$app"
ditto "$app" build/local/SnapCorner.app
printf 'Built %s/build/local/SnapCorner.app\n' "$PWD"

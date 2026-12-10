#!/bin/sh
set -e
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "xcodegen is required. Install it with: brew install xcodegen"
    exit 1
fi

signer=$(./configure-signing.sh)
xcodegen generate
xcodebuild -project SnapCorner.xcodeproj -scheme SnapCorner -configuration Release \
    -derivedDataPath build -destination 'generic/platform=macOS' \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build

APP="build/Build/Products/Release/SnapCorner.app"
codesign --verify --strict --all-architectures \
    -R="identifier \"com.sniplite.mac\" and certificate leaf = H\"$signer\"" "$APP"
echo "Built $APP"
if [ "$1" != "--no-open" ]; then
    open "$APP"
fi

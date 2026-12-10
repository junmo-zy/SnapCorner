#!/bin/sh
set -e
cd "$(dirname "$0")/.."
mkdir -p build/tests
swiftc -o build/tests/snapcorner-tests \
    Tests/main.swift \
    SnapCorner/Models/Config.swift \
    SnapCorner/Hotkeys/HotkeyManager.swift \
    SnapCorner/Localization/L10nTable.swift \
    SnapCorner/Localization/L10n.swift \
    SnapCorner/Support/DesignSystem.swift \
    SnapCorner/Support/ImageUtils.swift \
    SnapCorner/Editor/Annotation.swift \
    SnapCorner/Editor/AnnotationRenderer.swift \
    SnapCorner/LongCapture/ScrollingStitcher.swift
./build/tests/snapcorner-tests

if [ "${1:-}" = "--displays" ]; then
    sdk=${SNIPLITE_SDK:-$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null || xcrun --show-sdk-path)}
    find SnapCorner -name '*.swift' ! -name SnapCornerApp.swift -exec xcrun swiftc \
        -sdk "$sdk" -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
        -o build/tests/display-capture-tests Tests/DisplayCaptureTests.swift {} +
    ./build/tests/display-capture-tests
fi

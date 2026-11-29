#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

build_dir="$PWD/build"
app="$build_dir/Lyric Quick Look.app"
extension="$app/Contents/PlugIns/LyricPreview.appex"
target="$(uname -m)-apple-macosx13.0"
sdk="$(xcrun --sdk macosx --show-sdk-path)"

mkdir -p "$app/Contents/MacOS" "$extension/Contents/MacOS" "$build_dir/module-cache"
cp AppInfo.plist "$app/Contents/Info.plist"
cp PreviewInfo.plist "$extension/Contents/Info.plist"

xcrun swiftc -parse-as-library -O -sdk "$sdk" -target "$target" -module-cache-path "$build_dir/module-cache" \
    -module-name LyricQuickLook App.swift -o "$app/Contents/MacOS/LyricQuickLook"
xcrun swiftc -parse-as-library -O -sdk "$sdk" -target "$target" -module-cache-path "$build_dir/module-cache" \
    -module-name LyricPreviewExtension -application-extension \
    ExtensionMain.swift PreviewProvider.swift LyricPreview.swift TrackDetails.swift \
    -o "$extension/Contents/MacOS/LyricPreview"

codesign --force --sign - --entitlements Preview.entitlements "$extension"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$app"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

build_dir="$PWD/build"
app="$build_dir/Lyric Quick Look.app"
extension="$app/Contents/PlugIns/LyricPreview.appex"
sdk="$(xcrun --sdk macosx --show-sdk-path)"

mkdir -p "$app/Contents/MacOS" "$extension/Contents/MacOS" "$build_dir/module-cache"
cp AppInfo.plist "$app/Contents/Info.plist"
cp PreviewInfo.plist "$extension/Contents/Info.plist"

# Build for both Mac architectures and combine into universal
# binaries, so one build runs on Apple Silicon and Intel Macs.
# Minimum system version is macOS 13 (see the plists).
for arch in arm64 x86_64; do
    target="$arch-apple-macosx13.0"
    xcrun swiftc -parse-as-library -O -sdk "$sdk" -target "$target" -module-cache-path "$build_dir/module-cache" \
        -module-name LyricQuickLook App.swift Player.swift LyricPreview.swift TrackDetails.swift -o "$build_dir/LyricQuickLook-$arch"
    xcrun swiftc -parse-as-library -O -sdk "$sdk" -target "$target" -module-cache-path "$build_dir/module-cache" \
        -module-name LyricPreviewExtension -application-extension \
        ExtensionMain.swift PreviewProvider.swift LyricPreview.swift TrackDetails.swift \
        -o "$build_dir/LyricPreview-$arch"
done
xcrun lipo -create "$build_dir/LyricQuickLook-arm64" "$build_dir/LyricQuickLook-x86_64" \
    -output "$app/Contents/MacOS/LyricQuickLook"
xcrun lipo -create "$build_dir/LyricPreview-arm64" "$build_dir/LyricPreview-x86_64" \
    -output "$extension/Contents/MacOS/LyricPreview"
rm "$build_dir/LyricQuickLook-arm64" "$build_dir/LyricQuickLook-x86_64" \
   "$build_dir/LyricPreview-arm64" "$build_dir/LyricPreview-x86_64"

codesign --force --sign - --entitlements Preview.entitlements "$extension"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$app"

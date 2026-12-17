#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/build"
app="$out/Fader.app"
mkdir -p "$out/modules" "$out/Fader.iconset" "$app/Contents/MacOS" "$app/Contents/Resources"
export CLANG_MODULE_CACHE_PATH="$out/modules"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
swiftc -module-cache-path "$out/modules" Tools/Icon.swift -o "$out/icon"
"$out/icon" "$out/Fader.iconset" "$app/Contents/Resources/Fader.icns"
bins=()
for arch in ${ARCHS:-arm64 x86_64}; do
    echo "Building for ${arch}..."
    target="$arch-apple-macos14.2"
    clang -target "$target" -fobjc-arc -O2 -Wall -Werror -c Sources/Audio.m -o "$out/Audio-$arch.o"
    swiftc -module-cache-path "$out/modules" -target "$target" -swift-version 5 -O -whole-module-optimization -module-name Fader \
       -import-objc-header Sources/Audio.h Sources/*.swift "$out/Audio-$arch.o" -framework CoreAudio -framework AudioToolbox -o "$out/Fader-$arch"
    bins+=("$out/Fader-$arch")
done
lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Fader"
codesign -f -s "${SIGN_IDENTITY:--}" --options runtime "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
echo "Built $app"

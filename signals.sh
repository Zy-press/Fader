#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/modules
swiftc -module-cache-path "$PWD/build/modules" Tests/Signal.swift -o build/Signal
for i in 1 2; do
  app="build/FaderTest$i.app"
  mkdir -p "$app/Contents/MacOS"
  cp build/Signal "$app/Contents/MacOS/Signal"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>studio.zypress.signaltest$i</string>
<key>CFBundleExecutable</key><string>Signal</string>
<key>CFBundleName</key><string>Fader Test $i</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
  codesign --force --sign - "$app"
done

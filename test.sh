#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/modules
clang -Wall -Werror -O2 Tests/RenderTests.c -o build/RenderTests
build/RenderTests
clang -fobjc-arc -mmacosx-version-min=14.2 -c Sources/Audio.m -o build/TestAudio.o
swiftc -module-cache-path "$PWD/build/modules" -swift-version 5 -target "$(uname -m)-apple-macos14.2" -import-objc-header Sources/Audio.h Sources/HAL.swift Sources/Mixer.swift Tests/ModelTests.swift build/TestAudio.o -framework CoreAudio -framework AudioToolbox -o build/ModelTests
build/ModelTests

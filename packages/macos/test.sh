#!/bin/sh
# Runs the core tests and the app tests. Windows open and close while the app tests run.
set -eu
cd "$(dirname "$0")"
swift test --package-path MarkTextCore
xcodebuild -project "MarkText Native.xcodeproj" -scheme "MarkText Native" -derivedDataPath build/derived -quiet test

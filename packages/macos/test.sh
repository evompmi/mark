#!/bin/sh
# Runs the core tests and the app tests. Windows open and close while the app tests run.
set -eu
cd "$(dirname "$0")"
trap ./hide-builds.sh EXIT
swift test --package-path MarkTextCore
xcodebuild -project Mark.xcodeproj -scheme Mark -derivedDataPath build/derived.noindex -quiet test

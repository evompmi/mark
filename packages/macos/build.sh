#!/bin/sh
# Builds the editor page and the app. Usage: build.sh [Debug|Release]
# The result is build/MarkText Native.app
set -eu
cd "$(dirname "$0")"
configuration=${1:-Release}
pnpm() { npx -y pnpm@10.33.4 "$@"; }
if [ ! -d ../editor-host/node_modules ]; then
  pnpm -C ../.. --filter marktext-editor-host... install --ignore-scripts --frozen-lockfile
fi
pnpm -C ../editor-host build
xcodebuild -project "MarkText Native.xcodeproj" -scheme "MarkText Native" -configuration "$configuration" \
  -derivedDataPath build/derived -quiet build
rm -rf "build/MarkText Native.app"
cp -R "build/derived/Build/Products/$configuration/MarkText Native.app" build/

#!/bin/sh
# Builds the editor page and the app. Usage: build.sh [Debug|Release]
# The result is build/Märk.app
set -eu
cd "$(dirname "$0")"
configuration=${1:-Release}
pnpm() { npx -y pnpm@10.33.4 "$@"; }
if [ ! -d ../editor-host/node_modules ]; then
  pnpm -C ../.. --filter mark-editor-host... install --ignore-scripts --frozen-lockfile
fi
pnpm -C ../editor-host build
xcodebuild -project Mark.xcodeproj -scheme Mark -configuration "$configuration" \
  -derivedDataPath build/derived -quiet build
rm -rf "build/Märk.app"
cp -R "build/derived/Build/Products/$configuration/Märk.app" build/

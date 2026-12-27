#!/bin/sh
# Builds the editor page and the app. Usage: build.sh [Debug|Release]
# The result is build/Märk.app
set -eu
cd "$(dirname "$0")"
# Spotlight skips folders that end in `.noindex`.
configuration=${1:-Release}
pnpm() { npx -y pnpm@10.33.4 "$@"; }
if [ ! -d ../editor-host/node_modules ]; then
  pnpm -C ../.. --filter mark-editor-host... install --ignore-scripts --frozen-lockfile
fi
pnpm -C ../editor-host build
xcodebuild -project Mark.xcodeproj -scheme Mark -configuration "$configuration" \
  -derivedDataPath build/derived.noindex -quiet build
rm -rf "build/Märk.app"
cp -R "build/derived.noindex/Build/Products/$configuration/Märk.app" build/
./hide-builds.sh

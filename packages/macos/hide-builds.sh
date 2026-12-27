#!/bin/sh
# Makes macOS forget the copies of the app that Xcode builds and registers. They have the same name and
# bundle ID as the installed app, so macOS may open one of them instead.
cd "$(dirname "$0")"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for copy in "$PWD"/build/Märk.app "$PWD"/build/derived.noindex/Build/Products/*/Märk.app; do
  if [ -d "$copy" ]; then "$lsregister" -u "$copy" 2> /dev/null; fi
done
exit 0

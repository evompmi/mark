#!/bin/sh
# Builds the app and puts it into /Applications, replacing an earlier version. Settings and session stay.
set -eu
cd "$(dirname "$0")"
name="MarkText Native.app"
target="/Applications/$name"
new="/Applications/.$name.new"

check_not_running() {
  if pgrep -f "^$target/Contents/MacOS/" > /dev/null; then
    echo "MarkText is running. Quit it, then run this again." >&2
    exit 1
  fi
}

check_not_running
./build.sh Release
codesign --verify --deep --strict "build/$name"

# Copied under another name first, so a failed copy leaves the installed version alone.
rm -rf "$new"
ditto "build/$name" "$new"
check_not_running
rm -rf "$target"
mv "$new" "$target"

# The build copies have the same bundle ID. While macOS knows them, it may open one of them instead.
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for copy in "$PWD/build/$name" "$PWD"/build/derived/Build/Products/*/"$name"; do
  if [ -d "$copy" ]; then "$lsregister" -u "$copy" || true; fi
done
"$lsregister" -f "$target"
echo "Installed: $target"

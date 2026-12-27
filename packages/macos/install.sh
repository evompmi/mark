#!/bin/sh
# Builds the app and puts it into /Applications, replacing an earlier version. Settings and session stay.
set -eu
cd "$(dirname "$0")"
name="Märk.app"
target="/Applications/$name"
new="/Applications/.$name.new"

# macOS would keep the old version open and show it again instead of the new one.
check_not_running() {
  if [ -n "$(lsappinfo find bundleid=local.marktext.native)" ]; then
    echo "Märk is running. Quit it, then run this again." >&2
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

# Spotlight would list this copy next to the installed one.
rm -rf "build/$name"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$target"
echo "Installed: $target"

#!/bin/sh
# Usage: build.sh <web bundle folder>
# Make the bundle by building web-src with Vite inside a workspace that can
# resolve @muyajs/core (base './', target 'safari18').
set -eu
web=$1
cd "$(dirname "$0")"
app=build/MuyaHandTest.app/Contents
rm -rf build
mkdir -p "$app/MacOS" "$app/Resources"
cp -R "$web" "$app/Resources/web"
cp sample.md "$app/Resources/"
swiftc -swift-version 5 -O main.swift -o "$app/MacOS/MuyaHandTest"
cat > "$app/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MuyaHandTest</string>
<key>CFBundleIdentifier</key><string>local.muya.handtest</string>
<key>CFBundleName</key><string>MuyaHandTest</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - build/MuyaHandTest.app

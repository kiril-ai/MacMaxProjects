#!/bin/sh
set -e
cd "$(dirname "$0")"
APP=VinylPop.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O -target "$(uname -m)-apple-macos14.0" -swift-version 5 -parse-as-library VinylPop.swift -o "$APP/Contents/MacOS/VinylPop"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>VinylPop</string>
<key>CFBundleIdentifier</key><string>local.vinylpop</string>
<key>CFBundleName</key><string>VinylPop</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSAppleEventsUsageDescription</key><string>VinylPop reads and controls the song playing in Music.</string>
</dict></plist>
P
codesign --force -s - "$APP"

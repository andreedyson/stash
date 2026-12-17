#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app=build/Stash.app
mkdir -p "$app/Contents/"{MacOS,Resources} build/Stash.iconset
cp .build/release/Stash .build/release/StashWorker "$app/Contents/MacOS/"
swift scripts/icon.swift
iconutil -c icns build/Stash.iconset -o "$app/Contents/Resources/Stash.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Stash</string>
<key>CFBundleIdentifier</key><string>local.andre.Stash</string>
<key>CFBundleName</key><string>Stash</string>
<key>CFBundleIconFile</key><string>Stash</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Index screenshots in your Desktop folder.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Index images when Downloads watching is enabled.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ "${1:-}" == --install ]]; then
    ditto "$app" /Applications/Stash.app
fi

#!/bin/bash
# Builds Juggle and puts it together as an app at the path given (install.sh, and CI's download).
# Usage: bash scripts/bundle.sh <path to Juggle.app>
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:?Usage: bash scripts/bundle.sh <path to Juggle.app>}"
BUNDLE_ID="io.github.francisziv.juggle"

swift build -c release
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# (Put in place in one step: a copy written over the running app could take it down mid-save.)
cp .build/release/Juggle "$APP/Contents/MacOS/Juggle.new"
mv -f "$APP/Contents/MacOS/Juggle.new" "$APP/Contents/MacOS/Juggle"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Juggle</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Juggle</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Juggle brings the right Chrome tab, terminal tab or Claude window to the front when you click a session.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
touch "$APP" # so Finder and System Settings pick up the icon


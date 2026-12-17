#!/bin/bash
# Builds Juggle, installs it to ~/Applications, connects the Claude Code hooks and starts it.
# Usage: bash install.sh [--watch-desktop]
#   --watch-desktop  also turn on following the Claude desktop app (needs one Accessibility switch).
set -euo pipefail
cd "$(dirname "$0")"

APP="$HOME/Applications/Juggle.app"
BUNDLE_ID="io.github.francisziv.juggle"

if [ "$(uname)" != "Darwin" ]; then
  echo "Juggle is a macOS app; this isn't a Mac." >&2; exit 1
fi
if ! command -v swift >/dev/null 2>&1; then
  echo "Swift isn't installed. Run: xcode-select --install   (then run bash install.sh again)" >&2; exit 1
fi

echo "1/4 Building…"
swift build -c release

echo "2/4 Installing the app to ~/Applications…"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# (Put in place in one step: a copy written over the running app could take it down mid-save.)
cp .build/release/Juggle "$APP/Contents/MacOS/Juggle.new"
mv -f "$APP/Contents/MacOS/Juggle.new" "$APP/Contents/MacOS/Juggle"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/DoneBee.png "$APP/Contents/Resources/DoneBee.png"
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

echo "3/4 Connecting Claude Code hooks…"
mkdir -p "$HOME/.claude/hooks"
cp scripts/sessions-hook.sh "$HOME/.claude/hooks/sessions-hook.sh"
chmod +x "$HOME/.claude/hooks/sessions-hook.sh"
python3 scripts/add_hooks.py

echo "4/4 Starting…"
pkill -x Juggle >/dev/null 2>&1 || true
# Wait until the old copy has really quit; otherwise "open" just points at the copy that is closing.
for _ in $(seq 1 25); do
  pgrep -x Juggle >/dev/null 2>&1 || break
  sleep 0.2
done
# (Juggle quits the ordinary way when asked, to save its list first. One that does not answer is stopped.)
pkill -9 -x Juggle >/dev/null 2>&1 || true
# Each build is a new app to macOS, so an old Accessibility switch no longer applies to it.
# Clear it, so the app can ask cleanly (only matters if "Watch Claude desktop chats" is on).
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
if [ "${1:-}" = "--watch-desktop" ]; then
  defaults write "$BUNDLE_ID" watchDesktop -bool true
fi
open "$APP"
sleep 1
if ! pgrep -x Juggle >/dev/null 2>&1; then
  open "$APP"   # second try, in case the first one raced with the old copy quitting
  sleep 1
fi
if ! pgrep -x Juggle >/dev/null 2>&1; then
  echo "Juggle was installed but did not start. Try: open \"$APP\"" >&2
  exit 1
fi

echo
echo "Done. Juggle is the strip of icons on the right edge of your screen."
echo "Hover it to see your Claude sessions of the last 24 hours; drag the open list by its header to move it."
if [ "$(defaults read "$BUNDLE_ID" watchDesktop 2>/dev/null)" = "1" ]; then
  echo "Claude desktop app: System Settings opened on Accessibility. Turn on the 'Juggle' switch."
fi
echo "claude.ai in Chrome: run bash scripts/setup-chrome.sh"

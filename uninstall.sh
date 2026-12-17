#!/bin/bash
# Removes Juggle: the app, its hook, and its entries in ~/.claude/settings.json.
set -euo pipefail
cd "$(dirname "$0")"
BUNDLE_ID="io.github.francisziv.juggle"

pkill -x Juggle >/dev/null 2>&1 || true
# Juggle saves its list as it quits: wait until it has, so nothing is written back after the clean-up.
for _ in $(seq 1 25); do
  pgrep -x Juggle >/dev/null 2>&1 || break
  sleep 0.2
done
pkill -9 -x Juggle >/dev/null 2>&1 || true
python3 scripts/add_hooks.py --remove
rm -f "$HOME/.claude/hooks/sessions-hook.sh"
rm -rf "$HOME/Applications/Juggle.app"
tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Application Support/Juggle"
echo "Removed. If you loaded the Chrome extension, remove it in chrome://extensions."

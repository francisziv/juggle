#!/bin/bash
# Gets Chrome ready for loading the extension: opens chrome://extensions and copies the folder path.
# Chrome doesn't let a script load an extension, so three clicks are left to the user.
set -euo pipefail
DIR="$(cd "$(dirname "$0")/../chrome-extension" && pwd)"
printf '%s' "$DIR" | pbcopy
osascript -e 'tell application "Google Chrome" to activate' \
          -e 'tell application "Google Chrome" to open location "chrome://extensions"' >/dev/null 2>&1 \
  || echo "Open chrome://extensions in Chrome yourself."
cat <<MSG

In the Chrome page that just opened:
  1. Turn on "Developer mode" (top right).
  2. Click "Load unpacked".
  3. Press Cmd+Shift+G, paste (Cmd+V, the path is already copied), press Enter, then "Select".
Then reload any claude.ai tabs that were already open.

Extension folder: $DIR
(After updating this repo, click the reload arrow on the extension's card.)
MSG

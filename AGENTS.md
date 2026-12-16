# Installing Juggle (instructions for AI agents)

You are installing a macOS app (no Dock icon, just a floating panel) for the user. Do every step yourself; only stop for the few things macOS or Chrome require a person to click, and tell the user exactly what to click.

## 1. Check requirements

- macOS 13 or later (`sw_vers -productVersion`). On anything else, stop and say it's Mac-only.
- `swift --version` works. If not, run `xcode-select --install`, ask the user to finish the installer, then continue.

## 2. Get the code

Clone to a permanent place (the Chrome extension is loaded from this folder, so it must not move):

```bash
git clone https://github.com/francisziv/juggle ~/juggle
```

If `~/juggle` already exists, run `git pull` in it instead.

## 3. Install the app

```bash
cd ~/juggle && bash install.sh
```

This builds the app, puts it in `~/Applications`, copies the hook to `~/.claude/hooks/sessions-hook.sh`, adds it to `~/.claude/settings.json` (existing settings are kept, a `.bak` backup is made) and starts the panel. If the build fails, read the compiler error, fix it and run again.

Verify: `pgrep -x Juggle` prints a process id. Tell the user the panel is on the right edge of the screen and that sessions appear from their next message (already-open sessions pick up the hook on their next prompt).

## 4. Ask which optional parts they want

Ask once: "Do you also use claude.ai in Chrome, or the Claude desktop app?" Then do only what applies.

### claude.ai in Chrome

```bash
bash ~/juggle/scripts/setup-chrome.sh
```

It opens `chrome://extensions` and copies the extension folder's path. Chrome doesn't allow loading an extension from a script, so tell the user to:

1. Turn on **Developer mode** (top right).
2. Click **Load unpacked**.
3. Press Cmd+Shift+G, paste, press Enter, click **Select**.
4. Reload open claude.ai tabs.

The first click on a Chrome session in the panel makes macOS ask to let Juggle control Google Chrome; tell them to allow it.

### Claude desktop app

```bash
cd ~/juggle && bash install.sh --watch-desktop
```

System Settings opens on **Privacy & Security › Accessibility**, with **Juggle** already in the list and its switch off.

**The user must turn on the switch next to Juggle.** This step is required: until it is on, nothing from the Claude desktop app shows up. macOS never lets software turn it on, so you cannot do it for them. Tell them exactly:

1. In the System Settings window that just opened, find **Juggle** in the list.
2. Turn its switch on (Touch ID or the Mac password may be asked).

Before they do, say what it allows: Juggle can read the Claude app's window (button names, titles, addresses) to tell each session's status.

Then:

- Ask the user to confirm the switch is on. Do not report the desktop app part as done before they confirm. The app connects by itself a few seconds later, and the "Allow watching the Claude app" row in the panel disappears.
- If Juggle is not in the list: click **+** under the list, press Cmd+Shift+G, type `~/Applications`, choose **Juggle**, then turn its switch on.
- If System Settings didn't open: `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"`.
- The switch has to be turned on again after every update (`bash install.sh` makes a new build, which macOS treats as a new app). Remind the user each time you update.

## 5. Optional: start at login

Offer it; if they say yes:

```bash
osascript -e 'tell application "System Events" to make login item at end with properties {path:"'"$HOME"'/Applications/Juggle.app", hidden:false}'
```

## 6. Finish

Tell the user in two or three lines: the panel is installed, how to open it (hover the strip on the right edge), that **Control+Option+J** hides it and shows it again, and what is still waiting for a click of theirs, if anything.

## Updating and removing

- Update: `cd ~/juggle && git pull && bash install.sh`. Then the user reloads the extension in `chrome://extensions` and, if desktop watching is on, turns the Accessibility switch on again.
- Remove: `bash ~/juggle/uninstall.sh`.

## Questions users ask

- "How do I hide / close it?" Control+Option+J hides the panel and shows it again (also in the right-click menu). To quit completely: right-click the panel › Quit Juggle. To start it again: `open ~/Applications/Juggle.app`.
- "The panel disappeared." Press Control+Option+J, or run `open ~/Applications/Juggle.app`.
- "The shortcut does nothing." Another app may use the same keys. The shortcut is set in `Sources/Juggle/main.swift` (`kVK_ANSI_J`, `controlKey | optionKey`); change it there and run `bash install.sh`.

## Troubleshooting

- Claude desktop app sessions don't appear: first check that the Juggle switch is on in System Settings › Privacy & Security › Accessibility (it resets after every update), and that "Watch Claude desktop chats (beta)" is ticked in the panel's right-click menu.

- No sessions appear: send a new prompt in the session first. Then test the app with
  `echo '{"session_id":"t","hook_event_name":"UserPromptSubmit","cwd":"/tmp","prompt":"test"}' | ~/.claude/hooks/sessions-hook.sh` (a "test" row should appear; remove it with its ×).
- Desktop app session not detected: right-click the panel › **Save Claude app debug snapshot** while Claude is answering, and read `~/Desktop/juggle-debug.txt` (it contains on-screen text; don't share it without asking).

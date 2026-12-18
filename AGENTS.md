# Installing Juggle (instructions for AI agents)

You are installing a macOS app (no Dock icon, just a small widget at the edge of the screen and an icon in the menu bar) for the user. Do every step yourself; only stop for the few things macOS or Chrome require a person to click, and tell the user exactly what to click.

## 1. Check requirements

- macOS 13 or later (`sw_vers -productVersion`). On anything else, stop and say it's Mac-only.
- `swift --version` works. If not, run `xcode-select --install`, ask the user to finish the installer, then continue.

## 2. Get the code

Clone to a permanent place (the Chrome extension is loaded from this folder, so it must not move):

```bash
git clone https://github.com/juggle-team/juggle ~/juggle
```

If `~/juggle` already exists, run `git pull` in it instead.

## 3. Install the app

```bash
cd ~/juggle && bash install.sh
```

This builds the app, puts it in `~/Applications`, copies the hook to `~/.claude/hooks/sessions-hook.sh`, adds it to `~/.claude/settings.json` and to the `settings.json` of each other Claude Code config folder (`~/.claude-<name>`, and any folder Juggle has seen a `claude` run with through `CLAUDE_CONFIG_DIR`; existing settings are kept, a `.bak` backup is made of each file changed), adds Codex's approval hook to `~/.codex/hooks.json` when Codex is installed (tell the user to approve it once inside Codex: type `/hooks`) and starts the widget. If the build fails, read the compiler error, fix it and run again.

The first time it starts with something left to set up, Juggle opens a **Set Up Juggle** window listing the hooks, the desktop app's switch and the Chrome extension; the hooks are ticked already. If the user asks about it, it is safe to close (it reopens from the menu bar icon › Set Up Juggle…), and its buttons do the same as the steps below.

Verify: `pgrep -x Juggle` prints a process id. Tell the user the widget is the narrow strip of icons on the right edge of the screen (hovering it uncovers the full list beside the icons; they can drag the open list by its header up, down or to the left edge, and switch to a round button or to groups by account from the menu bar icon), and that hovering it lists their Claude sessions that are open right now. Sessions that were already open show their live status from their next prompt, when they pick up the hook.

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

Open claude.ai tabs are picked up without reloading them. The extension is loaded per Chrome profile: if they use claude.ai in several profiles (several accounts), they repeat these steps in each one.

Before they do, say what it reads: the status of the chat open in each claude.ai tab, their account's email, and the titles and times of their chats of the last 24 hours, sent only to the app on this Mac.

The first click on a Chrome session in the list makes macOS ask to let Juggle control Google Chrome; tell them to allow it.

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

- Ask the user to confirm the switch is on. Do not report the desktop app part as done before they confirm. The app connects by itself a few seconds later, and the "Allow watching the Claude app" row in the list disappears.
- If Juggle is not in the list: click **+** under the list, press Cmd+Shift+G, type `~/Applications`, choose **Juggle**, then turn its switch on.
- If System Settings didn't open: `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"`.
- The switch has to be turned on again after every update (`bash install.sh` makes a new build, which macOS treats as a new app). Remind the user each time you update.

## 5. Optional: start at login

Offer it; if they say yes:

```bash
osascript -e 'tell application "System Events" to make login item at end with properties {path:"'"$HOME"'/Applications/Juggle.app", hidden:false}'
```

## 6. Finish

Tell the user in two or three lines: the widget is installed, how to use it (hover the strip to see the whole list, click a session to go to it, drag the list's header to move it), that **Control+Option+J** opens the list with the keyboard (type, ↑ ↓, Return) and **Control+Option+N** goes to the next session that needs you, and what is still waiting for a click of theirs, if anything.

## Updating and removing

- Update: `cd ~/juggle && git pull && bash install.sh`. If desktop watching is on, the user turns the Accessibility switch on again. The Chrome extension reloads itself within a minute when its files change; only one older than 0.6 (see its card in `chrome://extensions`) must be reloaded once by hand.
- Remove: `bash ~/juggle/uninstall.sh`.

## Questions users ask

- "How do I hide / close it?" **Hide Widget** in the right-click menu or in the menu of Juggle's icon in the menu bar (where **Show Widget** brings it back). Control+Option+J opens the list even while the widget is hidden, and hides it again after. To quit completely: the menu bar icon › Quit Juggle, or right-click the widget › Quit Juggle. To start it again: `open ~/Applications/Juggle.app`.
- "The widget disappeared." Choose **Show Widget** in the menu of Juggle's icon in the menu bar, or run `open ~/Applications/Juggle.app`.
- "Can I change the shortcuts?" They are set in `Sources/Juggle/main.swift` (Control+Option+J opens the list, Control+Option+N goes to the next session that needs you); change the key there and install again.
- "A session I removed came back." A removed row returns only when that session is active again (a new message, Claude working, a question); restarting Juggle does not bring it back. Rows leave by themselves the moment their session is closed (pinned ones too; the pin comes back with the session).
- "How do I clear the whole list?" Right-click the widget (or open the menu bar icon's menu) › **Remove All Sessions…**, and confirm. **Clear Finished Sessions** removes only the finished ones they have already looked at.
- "What is the number on the button?" Sessions that finished or asked for something and that they haven't gone to yet. Clicking the row, or sending that session a new message, clears it.
- "The shortcut does nothing." Another app may use the same keys. The shortcut is set in `Sources/Juggle/main.swift` (`kVK_ANSI_J`, `controlKey | optionKey`); change it there and run `bash install.sh`.

## Troubleshooting

- Claude desktop app sessions don't appear: first check that the Juggle switch is on in System Settings › Privacy & Security › Accessibility (it resets after every update), and that **Watch Claude Desktop Chats (Beta)** is ticked in the widget's right-click menu.

- A Claude Code session shows no live status: send a new prompt in it first. Then test the app with
  `echo '{"session_id":"t","hook_event_name":"UserPromptSubmit","cwd":"/tmp","prompt":"test"}' | ~/.claude/hooks/sessions-hook.sh` (a "test" row should appear; remove it with its ×).
- claude.ai chats don't appear: the extension must be loaded in the Chrome profile that has claude.ai open, and at version 0.6 or later, which reloads itself after an update (an older one is reloaded once with the arrow on its card in `chrome://extensions`). Only chats open in a tab appear if claude.ai stopped answering the extension's request for the recent chats.
- A Codex session never shows Needs you: Codex runs Juggle's hook only once the user has approved it inside Codex (type `/hooks` there). It also stays off while `~/.codex/hooks.json` has another `PermissionRequest` hook of the user's own (it may approve calls itself); leave that hook as it is and tell the user why.
- Desktop app session not detected: right-click the widget › **Save Claude App Debug Snapshot** while Claude is answering, and read `~/Desktop/juggle-debug.txt` (it contains on-screen text; don't share it without asking).

# Juggle

Juggle your Claude sessions without dropping one. A small floating panel for macOS that shows all your live Claude sessions in one place: where each one runs, what it's about, and whether it is **thinking**, **needs you**, or **done**. Click a session to jump to its window or tab.

Unofficial community project, not affiliated with Anthropic.

## What it follows

| Where Claude runs | How | Setup |
| --- | --- | --- |
| Claude Code in Cursor, VS Code or a terminal | Claude Code hooks | Automatic |
| claude.ai in Chrome | Small Chrome extension | 3 clicks |
| ChatGPT desktop app and Codex (thinking / done only) | Reads the app's local records (`~/.codex` and its log) | Automatic |
| chatgpt.com in Chrome | Same Chrome extension | 3 clicks |
| Claude desktop app (chats and Code sessions, including cloud) | macOS Accessibility (beta) | 1 switch |
| Done desktop app (every agent in its side list) | Same Accessibility switch (beta) | 1 switch |

## Install

Needs macOS 13+, the Xcode command line tools (`xcode-select --install`) and Claude Code.

**With Claude Code:** paste this into a Claude Code session:

> Install https://github.com/francisziv/juggle by following its AGENTS.md

**By hand:**

```bash
git clone https://github.com/francisziv/juggle ~/juggle
cd ~/juggle
bash install.sh                 # builds the app, adds the hooks, starts the panel
bash scripts/setup-chrome.sh    # optional: claude.ai in Chrome
bash install.sh --watch-desktop # optional: Claude desktop app
```

For the Claude desktop app, System Settings opens on Privacy & Security › Accessibility: **turn on the switch next to Juggle**. Nothing from the desktop app shows up until you do.

## Use

- The panel sits on the right edge of the screen and shows one circle per session. Hover to slide it open.
- Click a session to jump to it. Click the **×** on a row to remove it.
- Drag the header to move the panel to another screen.
- Press **Control+Option+J** anywhere to hide the panel, and again to bring it back. Opening Juggle again from Spotlight also brings it back.
- Right-click for options (clear finished, hide, desktop watching, quit).

## Privacy

Everything stays on your Mac. The app only listens on `127.0.0.1`. Session titles are written by Claude Haiku through your own `claude` CLI, from the first lines of your prompts. With desktop watching on, the app reads the windows of the Claude and Done apps (button names, titles, addresses) to tell its status.

## Update and remove

```bash
cd ~/juggle && git pull && bash install.sh   # update
bash uninstall.sh                                     # remove
```

After an update, reload the Chrome extension in `chrome://extensions`, and turn the Accessibility switch on again if you use desktop watching (each build is a new app to macOS).

## Known limits

- Desktop app: only the session open in each window is seen, and status detection depends on the app's current interface.
- claude.ai: the Claude in Chrome side panel isn't covered.

MIT license.

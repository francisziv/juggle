# Juggle

Juggle your Claude sessions without dropping one. A small round widget for macOS that lists every Claude session of the last 24 hours in one place, grouped by where it runs and by account: what it's about, and whether it is **thinking**, **needs you**, or **done**. Click a session to jump to its window or tab, or to open it again if it was closed.

Unofficial community project, not affiliated with Anthropic.

## What it follows

| Where Claude runs | How | Setup |
| --- | --- | --- |
| Claude Code in Cursor, VS Code or a terminal | Claude Code hooks, and the session files Claude Code keeps on your Mac | Automatic |
| claude.ai in Chrome | Small Chrome extension | 3 clicks |
| Claude desktop app: Code and Cowork sessions | The app's own records on your Mac | Automatic |
| Claude desktop app: chats, and live status of what's open (including cloud) | macOS Accessibility (beta) | 1 switch |

Sessions are listed as soon as Juggle starts: you don't have to send a message first. Each account gets its own group (for example "CLI · you@work.com", "T3 Code · you@work.com", "Desktop app · you@work.com", "Web · you@home.com"); this covers several Claude Code config folders (`~/.claude`, `~/.claude-<name>`) and several copies of the desktop app.

## Install

Needs macOS 13+, the Xcode command line tools (`xcode-select --install`) and Claude Code.

**With Claude Code:** paste this into a Claude Code session:

> Install https://github.com/francisziv/juggle by following its AGENTS.md

**By hand:**

```bash
git clone https://github.com/francisziv/juggle ~/juggle
cd ~/juggle
bash install.sh                 # builds the app, adds the hooks, starts the widget
bash scripts/setup-chrome.sh    # optional: claude.ai in Chrome
bash install.sh --watch-desktop # optional: Claude desktop app
```

For the Claude desktop app, System Settings opens on Privacy & Security › Accessibility: **turn on the switch next to Juggle**. Nothing from the desktop app shows up until you do.

## Use

- The widget is a round button. Drag it anywhere, on any screen; it stays where you drop it.
- Hover it to open the list above it (below, when there's no room above). Type in the search box to filter; Esc clears it.
- Click a session to jump to it. A terminal session that was closed is continued (`claude --resume`, under the account it belongs to) in a new tab of the terminal you use: iTerm or Terminal. A Code session of the desktop app opens in the app.
- Click the **×** on a row to remove it. It comes back only if that session is active again. Sessions leave the list by themselves 24 hours after their last activity.
- When a session finishes, hits an error or needs you while the list is closed, its line pops up next to the button for a few seconds.
- The number on the button counts sessions that changed and that you haven't gone to yet. Those rows carry an orange dot until you click them or send them a new message.
- The button's icon juggles one ball per session that is working (none when nothing is), and its ring turns violet while one needs you.
- Press **Control+Option+J** anywhere to hide the widget, and again to bring it back. Opening Juggle again from Spotlight also brings it back.
- Right-click for options (clear finished, hide, desktop watching, quit).

## Privacy

Everything stays on your Mac. The app only listens on `127.0.0.1`, and keeps its list in `~/Library/Application Support/Juggle`.

- Titles are the ones Claude gave the sessions; Juggle doesn't write its own. Until a Claude Code session has one, the first line of your first message is shown.
- For Claude Code, Juggle reads the start and end of each recent transcript (`~/.claude*/projects`) for the title, folder and account, and the account's email from `.claude.json`. For the desktop app it reads the records of its Code and Cowork sessions.
- The Chrome extension reads the status of the chat open in each claude.ai tab, and asks claude.ai (as the page itself does) for your account's email and the titles and times of your chats of the last 24 hours. These addresses aren't a documented API; if one stops working, only open tabs are listed.
- With desktop watching on, the app reads the Claude app's window (button names, titles, addresses) to tell its status.

## Update and remove

```bash
cd ~/juggle && git pull && bash install.sh   # update
bash uninstall.sh                                     # remove
```

After an update, reload the Chrome extension in `chrome://extensions`, and turn the Accessibility switch on again if you use desktop watching (each build is a new app to macOS).

## Known limits

- Desktop app: chats are listed only once they have been open in a window (Code and Cowork sessions are listed from disk). Live status is seen only for the session open in each window, and depends on the app's current interface.
- claude.ai: the Claude in Chrome side panel isn't covered. A chat that isn't open in a tab is opened in Chrome's last used profile, which may be signed in to another account.
- A session counts as seen when you click it in Juggle, send it a new message, or have its claude.ai tab or desktop app window in front. For sessions in a terminal or an editor, Juggle can't tell that you were already looking.

MIT license.

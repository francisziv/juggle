# Juggle

Juggle your Claude sessions without dropping one. A small widget for macOS that lists every Claude session open right now in one place, whatever app, account and profile folder it runs in: what it's about, and whether it is **working**, **needs you**, or **done**. Click a session to jump to its window or tab.

Unofficial community project, not affiliated with Anthropic.

## What it follows

| Where Claude runs | How | Setup |
| --- | --- | --- |
| Claude Code in Cursor, VS Code or a terminal | Claude Code hooks, and the session files Claude Code keeps on your Mac | Automatic |
| claude.ai in Chrome | Small Chrome extension | 3 clicks |
| Claude desktop app: Code and Cowork sessions | The app's own records on your Mac | Automatic |
| Claude desktop app: chats, and live status of what's open (including cloud) | macOS Accessibility (beta) | 1 switch |
| ChatGPT desktop app and Codex (working / done): the last 24 hours while the app runs, and a Codex session while it works | The app's own records on your Mac (`~/.codex` and its log) | Automatic |

Sessions are listed as soon as Juggle starts: you don't have to send a message first. They come as one list (those that need you first, then those working, then the newest), and each row says where its session lives: "CLI · you@work.com", "T3 Code · you@work.com", "Desktop app · you@work.com", "Web · you@home.com". This covers several Claude Code config folders (`~/.claude`, `~/.claude-<name>`) and several copies of the desktop app; two config folders signed in to the same account are told apart by the folder's name ("CLI · claude-work"). Choose **Group by Account** in the menu bar icon's menu to split the list into one group per place and account instead.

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

- The widget is a narrow strip at the edge of the screen: the list of your sessions with only its icons showing. A violet disc with a question mark is a session that needs you (its row is lit violet too, in the strip as a tile behind its icon); Claude's orange spark, one that is working; a check, one that is done (bright, with an orange dot, until you have gone to it; dimmed after); an exclamation mark, one that hit an error.
- Prefer something smaller? Choose **Round Button** in the menu bar icon's menu: one round button that can sit anywhere on any screen, and the list opens above or below it.
- Hover the strip and the rest of the list is uncovered beside the icons; move away and it is covered again. The icons are the list's own, on its left, each in the same row closed and open, so the session you were looking at is still where your eye is. To move Juggle, drag the open list by its header (the row with "Juggle" and the six-dot grip): up or down, or across to the other edge of the screen. On the right edge of the screen the strip slides out to the left as it opens. The strip hangs from its top edge and grows or shrinks at the bottom as sessions come and go, so the icons above keep their places. Type in the search box to filter; Return goes to the first session found, Esc clears the search. To keep the list open all the time instead, choose **Always Open** in the menu bar icon's menu.
- Click a session to jump to it. A session running in iTerm or Terminal comes forward in its own tab (the first time, macOS asks whether Juggle may control that terminal). A session whose terminal is gone (from a notice about it, say) is continued (`claude --resume`, under the account it belongs to) in a new tab of the terminal you use: iTerm or Terminal. A Code session of the desktop app opens in the app.
- Click the **×** on a row to remove it. **Clear Finished Sessions** (in either menu) removes the finished ones you have already looked at. To empty the list at once, choose **Remove All Sessions…** in either menu. A removed session stays out of the list, also after Juggle restarts, and comes back only if it is active again. Juggle lists what is open: a Claude Code session while its process runs (it leaves the moment its terminal closes or you `/exit`), a claude.ai chat while a tab shows it, and, while a copy of the desktop app runs, every session of that copy active in the last 24 hours (its Code and Cowork sessions, and the account's Code sessions on claude.ai when Chrome is signed in to that account). Quitting a copy takes its sessions out of the list. Pinned or not; a pin comes back with its session.
- With **Group by Account** on, click a group's name to fold the group away; folded, its header says how many of its sessions need you, are working, or changed unseen. Searching looks inside folded groups too.
- Pin a session (the pin button on its row, or right-click) to keep it at the top of the list (above the groups, if you use them). A pin lasts across restarts: a pinned session comes back pinned whenever it is open again.
- When a session finishes, hits an error or needs you while the list is closed, it says so for a few seconds (twice as long for a question or an error): beside the strip, in a short line right next to that session's icon; next to the round button, as cards that stack up (the newest in front; put the mouse on them to spread them out and hold them, drag one to the right to dismiss it). Click one to go to its session.
- Sessions that changed and that you haven't gone to yet carry an orange dot on their icon (one that needs you says so already, and has none), in the strip and in the list, until you click them or send them a new message. The round button shows their number on its rim.
- A session that needs you while its row is out of sight (further down than the list reaches, or in a folded group) is named in a line under the list, with a **Jump** button.
- Juggle's mark juggles one ball per session that is working (none when nothing is). With Reduce Motion on (System Settings › Accessibility › Display), nothing in Juggle moves: the balls stand still, and the list opens and closes at once.
- Juggle is drawn as Liquid Glass: dark glass that what is behind it shows through, blurred. It is equally dark over anything, a white page as much as a dark editor, so the text on it stays easy to read. That needs macOS 26 or later (and a build made with the macOS 26 tools); on older versions it is a solid dark panel.
- Press **Control+Option+J** anywhere to hide the widget, and again to bring it back. Opening Juggle again from Spotlight also brings it back.
- Juggle's icon in the menu bar shows how many sessions need you. Its menu hides the widget or shows it again, switches between the side strip and the round button and between a list that opens on hover and one that is always open, and has the other options (remove finished sessions, remove all sessions, desktop watching, quit). Right-clicking the widget gives the same options. A widget you hid stays hidden the next time Juggle starts.

## Privacy

Everything stays on your Mac. The app only listens on `127.0.0.1`, and keeps its list in `~/Library/Application Support/Juggle`.

- Titles are the ones Claude gave the sessions; Juggle doesn't write its own. Until a Claude Code session has one, the first line of your first message is shown.
- For Claude Code, Juggle reads the start and end of each recent transcript (`<config folder>/projects`) for the title, folder and account, and the account's email from `.claude.json`. For the desktop app it reads the records of its Code and Cowork sessions.
- To find the folders Claude keeps its profiles in, whatever they are called, Juggle looks once a minute at the command line of running `claude` processes and copies of the Claude app (the `--user-data-dir` they were started with, and `CLAUDE_CONFIG_DIR`). It keeps the folders it found in `~/Library/Application Support/Juggle/profiles.json`, and nothing else from those processes.
- The Chrome extension reads the status of the chat open in each claude.ai tab, and asks claude.ai (as the page itself does) for your account's email and the titles and times of your recent chats. It tells Juggle which chats and Code sessions your claude.ai tabs show, the moment a tab opens, closes or moves on. For Claude Code sessions on the web (claude.ai/code) it asks claude.ai every half minute for their state (working, needs you, done, hit an error), the way the Code page fills its sidebar; a session is listed while a tab or a desktop app window shows it. These addresses aren't a documented API; if one stops working, only open tabs are listed.
- With desktop watching on, the app reads the Claude app's window (button names, titles, addresses) to tell its status. While a session in VS Code or Cursor is marked unseen, it also reads the title of that editor's front window, to tell when you have opened the session's tab.
- For ChatGPT and Codex, Juggle reads, without changing anything, the app's list of chats (`~/.codex/sqlite`) for their titles and times, the files of Codex sessions (`~/.codex/sessions`) for whether a turn is running, and the app's log (`~/Library/Logs/com.openai.codex`) for which chats are being answered. These are the app's internal files: if an update changes them, ChatGPT rows stop appearing.

## Update and remove

```bash
cd ~/juggle && git pull && bash install.sh   # update
bash uninstall.sh                                     # remove
```

After an update, turn the Accessibility switch on again if you use desktop watching (each build is a new app to macOS). The Chrome extension reloads itself within a minute when its files change (from version 0.6; an older one must be reloaded once in `chrome://extensions`).

## Known limits

- Desktop app: chats are listed only once they have been open in a window (Code and Cowork sessions are listed from disk). Live status is seen only for the session open in each window, and depends on the app's current interface.
- claude.ai: the Claude in Chrome side panel isn't covered. A chat that isn't open in a tab is opened in Chrome's last used profile, which may be signed in to another account.
- A session counts as seen when you click it in Juggle, send it a new message, or have its claude.ai tab, its desktop app window or (with desktop watching on) its Claude tab in VS Code or Cursor in front. For sessions in a terminal, Juggle can't tell that you were already looking.

## Sponsors

Juggle is supported by:

<p>
  <a href="https://www.altahq.com"><picture><source media="(prefers-color-scheme: dark)" srcset="Resources/sponsors/alta-white.svg"><img src="Resources/sponsors/alta.svg" alt="Alta" height="32" align="middle"></picture></a>
  &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://blocks.diy"><picture><source media="(prefers-color-scheme: dark)" srcset="Resources/sponsors/blocks-white.svg"><img src="Resources/sponsors/blocks.svg" alt="Blocks" height="44" align="middle"></picture></a>
</p>

## License

MIT license.

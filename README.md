<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/logo-dark.gif">
  <img src="docs/images/logo-light.gif" width="128" alt="Juggle's icon: a three-loop knot in violet and orange, with three balls juggled round it">
</picture>

# Juggle

**Every Claude session you have open, in one widget on your Mac.**

Claude Code in any terminal or editor, the Claude desktop app and claude.ai, plus ChatGPT and Codex:<br>
see which one needs you, which is working and which is done, and go to it in one click.<br>
Keep it as a slim strip at the edge of your screen, or as a round button you put anywhere.

[![macOS 13 or later](https://img.shields.io/badge/macOS-13%2B-1f1a33?logo=apple&logoColor=white)](#install)
[![MIT license](https://img.shields.io/github/license/francisziv/juggle?color=7c5cff)](LICENSE)
[![Last commit](https://img.shields.io/github/last-commit/francisziv/juggle?color=d97757)](https://github.com/francisziv/juggle/commits/main)

[Install](#install) · [What it follows](#what-it-follows) · [Privacy](#privacy) · [Guide](docs/GUIDE.md)

</div>

<br>

<img src="docs/images/hero.jpg" alt="Juggle open at the right edge of a Mac desktop: a list grouped by where each session runs (CLI, Desktop app, Web, Codex) and by account, with a session that needs you at the top, three working, one that hit an error and two that are done">

<sub>Grouped by account (one choice in the menu). Drawn from Juggle's own views with example sessions: `bash scripts/readme-shots.sh`.</sub>

## Why Juggle

You start Claude in a terminal, ask the desktop app something, leave a claude.ai tab thinking, and an hour later you are clicking through windows looking for the one that has been waiting on you. Juggle keeps all of them in one place:

- **One list for every place Claude runs.** Terminals and editors (iTerm, Terminal, Warp, Ghostty, Cursor, VS Code), every copy of the Claude desktop app, claude.ai in Chrome, and ChatGPT and Codex. Each session says where it lives and under which account, so work and personal sit side by side without mixing.
- **It tells you when one needs you.** A violet question mark the moment Claude asks for approval or a choice, and a short notice beside the strip if the list is closed.
- **Only what is open.** A Claude Code session is listed while it runs, a claude.ai chat while a tab shows it, and the Claude or ChatGPT app's chats of the last day while that app runs and still has them. Close, archive or delete it and it goes.
- **One click goes back.** To its tab in iTerm or Terminal, its editor, its desktop app window (in the copy signed in to the right account) or its claude.ai tab. A terminal session you closed is continued with `claude --resume`.
- **Two ways to keep it, both out of the way.** A strip one icon wide at either edge of the screen, where hovering slides the list out with every icon kept in its row. Or a round widget you drag anywhere, juggling one ball for each session at work, with a count of what changed since you looked; hover it and the list opens beside it.
- **Nothing leaves your Mac.** No account, no server, no analytics: the app makes no connections of its own and listens only on `127.0.0.1`. [What it reads](#privacy).

Juggle never types into your sessions or answers for you: it watches, and takes you there. It is free, MIT-licensed and for macOS only.

## Install

Needs macOS 13 or later, the Xcode command line tools (`xcode-select --install`) and Claude Code.

**With Claude Code:** paste this into a Claude Code session, and it installs everything and tells you what to click:

> Install https://github.com/francisziv/juggle by following its AGENTS.md

**By hand:**

```bash
git clone https://github.com/francisziv/juggle ~/juggle
cd ~/juggle
bash install.sh                 # builds the app, adds the Claude Code hooks, starts the widget
bash scripts/setup-chrome.sh    # optional: claude.ai in Chrome
bash install.sh --watch-desktop # optional: the Claude desktop app
```

For the Claude desktop app, System Settings opens on Privacy & Security › Accessibility: **turn on the switch next to Juggle**. Nothing from the desktop app shows up until you do. ChatGPT and Codex need no setup.

## A look around

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/images/strip-opens.gif" alt="The closed strip of icons at the screen's edge slides open into the full list; each icon stays in its row">
<p><b>Side strip.</b> Closed, a strip of icons at the screen's edge; hovered, the list. The icons are the list's own, so the session you were looking at is still where your eye is. Drag the open list by its header to either edge.</p>
</td>
<td width="50%" valign="top">
<img src="docs/images/widget.jpg" alt="The round widget near the corner of the screen, juggling balls for the sessions at work with a count of 2 on its rim, and the list open above it">
<p><b>Round widget.</b> A button you drag anywhere on screen. It juggles one ball per working session, its ring turns violet and pulses when a session needs you, and its badge counts what changed since you looked. Hover it and the list opens beside it.</p>
</td>
</tr>
</table>

Switch between them in the menu bar icon's menu, under <b>Show As</b>.

<img src="docs/images/notice.jpg" alt="Beside the closed strip, a notice reads: Migrate billing to Stripe webhooks, Needs you">

**It speaks up.** When a session finishes, hits an error or needs you while the list is closed, a short notice beside it says so. Click it to go there.

<img src="docs/images/statuses.png" alt="The six status symbols: Needs you, Working, ChatGPT or Codex working, Done but not seen yet, Done, Hit an error">

| Symbol | Means |
| --- | --- |
| Violet question mark | Needs you: Claude asked for approval or a choice |
| Claude's orange spark, turning | Working |
| OpenAI's knot, turning | ChatGPT or Codex working |
| Check with an orange dot | Done, and you haven't looked yet |
| Check | Done |
| Exclamation mark | Hit an error |

More in the [guide](docs/GUIDE.md): group by account and fold groups, pin a session to the top, search (Return goes to the first match), a list that stays open, and **Control+Option+J** to hide or show Juggle from anywhere. The menu bar icon shows how many sessions need you.

## What it follows

| Where it runs | How Juggle knows | Setup |
| --- | --- | --- |
| Claude Code in a terminal, Cursor or VS Code | Claude Code hooks, and the session files Claude Code keeps on your Mac | Automatic |
| claude.ai in Chrome | A small Chrome extension | 3 clicks |
| Claude desktop app: Code and Cowork sessions | The app's own records on your Mac | Automatic |
| Claude desktop app: chats, and live status of what's open (including cloud) | macOS Accessibility (beta) | 1 switch |
| ChatGPT desktop app and Codex (working / done): the last 24 hours while the app runs, and a Codex session while it works | The app's own records on your Mac (`~/.codex` and its log) | Automatic |

Several Claude Code config folders (`~/.claude`, `~/.claude-<name>`) and several copies of the desktop app are all found from what is running, whatever their folders are called. Sessions appear as soon as Juggle starts, with no message needed first; the [guide](docs/GUIDE.md#the-order-and-the-labels) says how the list is ordered and labelled.

## Privacy

Everything stays on your Mac. The app makes no network connections of its own, only listens on `127.0.0.1`, and keeps its list in `~/Library/Application Support/Juggle`.

<details>
<summary><b>Exactly what Juggle reads</b></summary>

- Titles are the ones Claude gave the sessions; Juggle doesn't write its own. Until a Claude Code session has one, the first line of your first message is shown.
- For Claude Code, Juggle reads the start and end of each recent transcript (`<config folder>/projects`) for the title, folder and account, and the account's email from `.claude.json`. For the desktop app it reads the records of its Code and Cowork sessions.
- To find the folders Claude keeps its profiles in, whatever they are called, Juggle looks once a minute at the command line of running `claude` processes and copies of the Claude app (the `--user-data-dir` they were started with, and `CLAUDE_CONFIG_DIR`). It keeps the folders it found in `~/Library/Application Support/Juggle/profiles.json`, and nothing else from those processes.
- The Chrome extension reads the status of the chat open in each claude.ai tab, and asks claude.ai (as the page itself does) for your account's email and the titles and times of your recent chats. It tells Juggle which chats and Code sessions your claude.ai tabs show, the moment a tab opens, closes or moves on. For Claude Code sessions on the web (claude.ai/code) it asks claude.ai every half minute for their state (working, needs you, done, hit an error), the way the Code page fills its sidebar; a session is listed while a tab or a desktop app window shows it. These addresses aren't a documented API; if one stops working, only open tabs are listed.
- With desktop watching on, the app reads the Claude app's window (button names, titles, addresses) to tell its status. While a session in VS Code or Cursor is marked unseen, it also reads the title of that editor's front window, to tell when you have opened the session's tab.
- For ChatGPT and Codex, Juggle reads, without changing anything, the app's list of chats (`~/.codex/sqlite`) for their titles and times, the files of Codex sessions (`~/.codex/sessions`) for whether a turn is running, and the app's log (`~/Library/Logs/com.openai.codex`) for which chats are being answered. These are the app's internal files: if an update changes them, ChatGPT rows stop appearing.

</details>

## Status

Juggle is new (first released in December 2026) and changing fast. Part of it reads other apps' internal files and windows (the Claude desktop app, claude.ai's pages, ChatGPT), so an update to one of those can break that part until Juggle catches up; the rest keeps working. Bugs and ideas: [issues](https://github.com/francisziv/juggle/issues).

<details>
<summary><b>Known limits</b></summary>

- Desktop app: chats are listed only once they have been open in a window (Code and Cowork sessions are listed from disk). Live status is seen only for the session open in each window, and depends on the app's current interface. A Code session archived or deleted in the app leaves once a window of that copy shows the Code view with its sidebar open (that list is how Juggle sees what the app still has).
- claude.ai: the Claude in Chrome side panel isn't covered. A chat that isn't open in a tab is opened in Chrome's last used profile, which may be signed in to another account.
- A session counts as seen when you click it in Juggle, send it a new message, or have its claude.ai tab, its desktop app window or (with desktop watching on) its Claude tab in VS Code or Cursor in front. For sessions in a terminal, Juggle can't tell that you were already looking.

</details>

## Update and remove

```bash
cd ~/juggle && git pull && bash install.sh   # update
bash uninstall.sh                                     # remove
```

After an update, turn the Accessibility switch on again if you use desktop watching (each build is a new app to macOS). The Chrome extension reloads itself within a minute when its files change (from version 0.6; an older one must be reloaded once in `chrome://extensions`).

## Contributing

`bash scripts/check.sh` runs what CI runs: lint, type check, unit and end-to-end tests. If a change alters what Juggle looks like, `bash scripts/readme-shots.sh` redraws this page's pictures.

## Sponsors

Juggle is supported by:

<p>
  <a href="https://blocks.diy"><picture><source media="(prefers-color-scheme: dark)" srcset="Resources/sponsors/blocks-white.svg"><img src="Resources/sponsors/blocks.svg" alt="Blocks" height="44" align="middle"></picture></a>
  &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://www.altahq.com"><picture><source media="(prefers-color-scheme: dark)" srcset="Resources/sponsors/alta-white.svg"><img src="Resources/sponsors/alta.svg" alt="Alta" height="32" align="middle"></picture></a>
</p>

## Contributors

<p align="center">
  <a href="https://github.com/doneumark"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/contributors/doneumark-dark.png"><img src="docs/images/contributors/doneumark-light.png" width="150" alt="Don Neumark (@doneumark)"></picture></a>
  <a href="https://github.com/francisziv"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/contributors/francisziv-dark.png"><img src="docs/images/contributors/francisziv-light.png" width="150" alt="Ziv Francis (@francisziv)"></picture></a>
  <a href="https://github.com/francisziv/juggle/graphs/contributors"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/contributors/more-dark.png"><img src="docs/images/contributors/more-light.png" width="150" alt="Two more contributors"></picture></a>
</p>

## License

[MIT](LICENSE). Unofficial community project, not affiliated with Anthropic or OpenAI.

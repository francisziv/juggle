#!/usr/bin/env python3
"""Add the Juggle hook to the settings.json of every Claude Code config folder: ~/.claude, each one
Juggle has seen in use (CLAUDE_CONFIG_DIR can point anywhere), and each ~/.claude-<name>; and, when Codex is
installed (~/.codex exists), to Codex's ~/.codex/hooks.json. Keeps everything else and makes a backup of each
file it changes. With --remove, take it out again.

THE CONTRACT (anything else that installs these hooks, such as the app's own setup checklist, must write
exactly these entries, so that each installer finds, keeps and removes the other's):

Claude Code, in <config folder>/settings.json, under "hooks", one group appended per event:
    "<Event>": [{"hooks": [{"type": "command", "command": HOOK_CMD, "timeout": 5}]}]
  with "matcher": "*" in the group for the events in NEEDS_MATCHER. Events: EVENTS, plus each of
  NEWER_EVENTS when the `claude --version` here is at least that version or the file already has that event.
  HOOK_CMD is "<home>/.claude/hooks/sessions-hook.sh" exactly (not quoted), in every config folder.

Codex, in ~/.codex/hooks.json (only when ~/.codex exists), under "hooks", one group appended:
    "PermissionRequest": [{"hooks": [{"type": "command", "command": CODEX_CMD, "timeout": 5}]}]
  with no matcher (every tool). CODEX_CMD is HOOK_CMD shell-quoted (Codex runs it with `sh -lc`; a path
  without spaces stays as it is) followed by " codex": the script then sends the header "X-Juggle-Source: codex",
  which is how Juggle's HookServer tells Codex's events from Claude Code's.
  The group is only ever appended, never put before the user's own: Codex keys a hook's approval by its
  place in the file. Nothing else in the file is touched, and never its trust: Codex asks the user to
  approve a new hook once, inside Codex (`/hooks`). No installer writes a "trusted_hash" or any other state.

An entry is "ours" when its command is exactly HOOK_CMD (Claude Code) or CODEX_CMD (Codex); --remove takes out
only those, and drops a group or an event left empty."""
import json
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

HOOK_CMD = str(Path.home() / ".claude" / "hooks" / "sessions-hook.sh")
CODEX_CMD = shlex.quote(HOOK_CMD) + " codex"
EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]
# Events only newer versions of Claude Code know, with the version that knows them for sure. One is
# added when the Claude Code here is at least that new, or when the settings file already uses it.
# (An older Claude Code skips an event it does not know, but says so with a warning.)
# PermissionRequest names the exact call a permission prompt is about (the ask's words); PostToolUseFailure
# ends a call that failed (the activity's).
NEWER_EVENTS = {"PermissionRequest": (2, 0, 45), "PostToolUseFailure": (2, 1, 119),
                "StopFailure": (2, 1, 267), "Interrupt": (2, 1, 335)}
NEEDS_MATCHER = {"PreToolUse", "PostToolUse", "PermissionRequest", "PostToolUseFailure"}
CODEX_HOME = Path.home() / ".codex"
CODEX_EVENTS = ["PermissionRequest"]


def claude_version():
    """The version of the `claude` on the PATH, if there is one that answers."""
    try:
        out = subprocess.run(["claude", "--version"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    found = re.search(r"(\d+)\.(\d+)\.(\d+)", out)
    return tuple(int(n) for n in found.groups()) if found else None


def config_folders():
    """~/.claude, every config folder Juggle has seen in use (any name, anywhere: its profiles.json), and
    each ~/.claude-<name> that is a config folder (it has settings or sessions). One entry per real folder."""
    home = Path.home()
    candidates = [home / ".claude"]
    known = home / "Library" / "Application Support" / "Juggle" / "profiles.json"
    try:
        for entry in json.loads(known.read_text()):
            if entry.get("kind") == "cli" and entry.get("real"):
                candidates.append(Path(entry["real"]))
    except (OSError, ValueError, AttributeError):
        pass
    candidates += sorted(home.glob(".claude-*"))
    found, seen = [], set()
    for folder in candidates:
        real = folder.resolve()
        if real in seen or not folder.is_dir() or "backup" in folder.name:
            continue
        if folder == home / ".claude" or (folder / "settings.json").exists() or (folder / "projects").is_dir():
            seen.add(real)
            found.append(folder)
    return found


def read(path):
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text() or "{}")
    except json.JSONDecodeError:
        return None


def remove(path, command=HOOK_CMD):
    settings = read(path)
    if not isinstance(settings, dict) or not isinstance(settings.get("hooks"), dict):
        return False
    hooks = settings["hooks"]
    changed = False
    for event in list(hooks):
        groups = []
        for g in hooks[event]:
            kept = [h for h in g.get("hooks", []) if h.get("command") != command]
            changed |= len(kept) != len(g.get("hooks", []))
            g["hooks"] = kept
            if kept:
                groups.append(g)
        if groups:
            hooks[event] = groups
        else:
            del hooks[event]
    if not hooks:
        del settings["hooks"]
    if changed:
        shutil.copy(path, path.with_suffix(".json.bak"))
        path.write_text(json.dumps(settings, indent=2) + "\n")
    return changed


def add(path, version):
    settings = read(path)
    if settings is None:
        print(f"  {path}: not valid JSON, left as it is. Fix it and run again.")
        return
    hooks = settings.setdefault("hooks", {})
    newer = [e for e, since in NEWER_EVENTS.items() if e in hooks or (version and version >= since)]
    added = []
    for event in EVENTS + newer:
        groups = hooks.setdefault(event, [])
        if any(h.get("command") == HOOK_CMD for g in groups for h in g.get("hooks", [])):
            continue
        group = {"hooks": [{"type": "command", "command": HOOK_CMD, "timeout": 5}]}
        if event in NEEDS_MATCHER:
            group["matcher"] = "*"
        groups.append(group)
        added.append(event)
    if not added:
        print(f"  {path}: already set up")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        shutil.copy(path, path.with_suffix(".json.bak"))
    path.write_text(json.dumps(settings, indent=2) + "\n")
    print(f"  {path}: hooks added for " + ", ".join(added))


def add_codex(path):
    """Codex's hook (see the contract above): appended to ~/.codex/hooks.json, nothing else changed."""
    settings = read(path)
    if settings is None or not isinstance(settings, dict) or not isinstance(settings.get("hooks", {}), dict):
        print(f"  {path}: not valid JSON, left as it is. Fix it and run again.")
        return
    hooks = settings.setdefault("hooks", {})
    added = []
    for event in CODEX_EVENTS:
        groups = hooks.setdefault(event, [])
        if any(h.get("command") == CODEX_CMD for g in groups for h in g.get("hooks", [])):
            continue
        groups.append({"hooks": [{"type": "command", "command": CODEX_CMD, "timeout": 5}]})
        added.append(event)
    if not added:
        print(f"  {path}: already set up")
        return
    if path.exists():
        shutil.copy(path, path.with_suffix(".json.bak"))
    path.write_text(json.dumps(settings, indent=2) + "\n")
    print(f"  {path}: hook added for " + ", ".join(added) + ". Approve it once in Codex: type /hooks")


folders = config_folders()
if "--remove" in sys.argv:
    for folder in folders:
        if remove(folder / "settings.json"):
            print(f"  {folder / 'settings.json'}: hooks removed")
    if remove(CODEX_HOME / "hooks.json", CODEX_CMD):
        print(f"  {CODEX_HOME / 'hooks.json'}: hook removed")
    sys.exit(0)

version = claude_version()
for folder in folders:
    add(folder / "settings.json", version)
if CODEX_HOME.is_dir():
    add_codex(CODEX_HOME / "hooks.json")

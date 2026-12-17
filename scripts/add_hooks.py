#!/usr/bin/env python3
"""Add the Juggle hook to the settings.json of every Claude Code config folder: ~/.claude, each one
Juggle has seen in use (CLAUDE_CONFIG_DIR can point anywhere), and each ~/.claude-<name>. Keeps everything else and
makes a backup of each file it changes. With --remove, take it out again."""
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

HOOK_CMD = str(Path.home() / ".claude" / "hooks" / "sessions-hook.sh")
EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]
# Events only newer versions of Claude Code know, with the version that knows them for sure. One is
# added when the Claude Code here is at least that new, or when the settings file already uses it.
# (An older Claude Code skips an event it does not know, but says so with a warning.)
NEWER_EVENTS = {"StopFailure": (2, 1, 267), "Interrupt": (2, 1, 335)}
NEEDS_MATCHER = {"PreToolUse", "PostToolUse"}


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


def remove(path):
    settings = read(path)
    if not settings or "hooks" not in settings:
        return False
    hooks = settings["hooks"]
    changed = False
    for event in list(hooks):
        groups = []
        for g in hooks[event]:
            kept = [h for h in g.get("hooks", []) if h.get("command") != HOOK_CMD]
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


folders = config_folders()
if "--remove" in sys.argv:
    for folder in folders:
        if remove(folder / "settings.json"):
            print(f"  {folder / 'settings.json'}: hooks removed")
    sys.exit(0)

version = claude_version()
for folder in folders:
    add(folder / "settings.json", version)

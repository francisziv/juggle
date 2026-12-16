#!/usr/bin/env python3
"""Add the Juggle hook to ~/.claude/settings.json (keeps everything else, makes a backup).
With --remove, take it out again."""
import json
import shutil
import sys
from pathlib import Path

HOOK_CMD = str(Path.home() / ".claude" / "hooks" / "sessions-hook.sh")
EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]
# Events only newer versions of Claude Code know. They are added only when the settings file already uses
# them (so this Claude Code knows them): an unknown event name could make it reject the whole file.
NEWER_EVENTS = ["StopFailure"]
NEEDS_MATCHER = {"PreToolUse", "PostToolUse"}

settings_path = Path.home() / ".claude" / "settings.json"
settings_path.parent.mkdir(parents=True, exist_ok=True)

settings = {}
if settings_path.exists():
    text = settings_path.read_text() or "{}"
    try:
        settings = json.loads(text)
    except json.JSONDecodeError:
        sys.exit(f"Could not read {settings_path} (invalid JSON). Fix it and run again.")
    shutil.copy(settings_path, settings_path.with_suffix(".json.bak"))

if "--remove" in sys.argv:
    hooks = settings.get("hooks", {})
    for event in list(hooks):
        groups = []
        for g in hooks[event]:
            g["hooks"] = [h for h in g.get("hooks", []) if h.get("command") != HOOK_CMD]
            if g["hooks"]:
                groups.append(g)
        if groups:
            hooks[event] = groups
        else:
            del hooks[event]
    if "hooks" in settings and not settings["hooks"]:
        del settings["hooks"]
    if settings_path.exists():
        settings_path.write_text(json.dumps(settings, indent=2) + "\n")
    print("Hooks removed.")
    sys.exit(0)

hooks = settings.setdefault("hooks", {})
added = []
for event in EVENTS + [e for e in NEWER_EVENTS if e in hooks]:
    groups = hooks.setdefault(event, [])
    already = any(
        h.get("command") == HOOK_CMD
        for g in groups for h in g.get("hooks", [])
    )
    if already:
        continue
    group = {"hooks": [{"type": "command", "command": HOOK_CMD, "timeout": 5}]}
    if event in NEEDS_MATCHER:
        group["matcher"] = "*"
    groups.append(group)
    added.append(event)

settings_path.write_text(json.dumps(settings, indent=2) + "\n")
print("Hooks added for: " + (", ".join(added) if added else "nothing new (already set up)"))

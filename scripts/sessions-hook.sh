#!/bin/bash
# Claude Code (and Codex) hook → Juggle sidebar.
# Forwards the hook's JSON (stdin) to the local app. Never blocks or fails Claude Code or Codex, and prints
# nothing: a hook that printed a decision would be Juggle approving things.
# ("Expect:" stops curl from waiting a second for a go-ahead before it sends a large report.)
# With the argument "codex" (Codex's hooks.json, see add_hooks.py) the event is marked as Codex's.

source_header=()
if [ "${1:-}" = "codex" ]; then
  source_header=(-H "X-Juggle-Source: codex")
fi

curl -s -m 1 -X POST "http://127.0.0.1:47823/event" \
  -H "Content-Type: application/json" \
  -H "X-Juggle: 1" \
  -H "Expect:" \
  -H "X-App-Bundle: ${__CFBundleIdentifier:-}" \
  -H "X-Term-Program: ${TERM_PROGRAM:-}" \
  -H "X-Entrypoint: ${CLAUDE_CODE_ENTRYPOINT:-}" \
  "${source_header[@]}" \
  --data-binary @- >/dev/null 2>&1
exit 0

#!/bin/bash
# Claude Code hook → Juggle sidebar.
# Forwards the hook's JSON (stdin) to the local app. Never blocks or fails Claude Code.

curl -s -m 1 -X POST "http://127.0.0.1:47823/event" \
  -H "Content-Type: application/json" \
  -H "X-Juggle: 1" \
  -H "X-App-Bundle: ${__CFBundleIdentifier:-}" \
  -H "X-Term-Program: ${TERM_PROGRAM:-}" \
  -H "X-Entrypoint: ${CLAUDE_CODE_ENTRYPOINT:-}" \
  --data-binary @- >/dev/null 2>&1
exit 0

#!/bin/bash
# Draws the README's pictures into docs/images from Juggle's own views, with example sessions
# (see Tests/JuggleTests/ReadmeShots.swift). Run it after a change to how Juggle looks.
set -euo pipefail
cd "$(dirname "$0")/.."
JUGGLE_SHOTS=1 swift test --filter ReadmeShots
ls -l docs/images

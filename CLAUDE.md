# Juggle

To install or update this project for a user, follow [AGENTS.md](AGENTS.md).

## Changing the code

Juggle runs on macOS 13 and builds in Swift 5 mode (`Package.swift`). Both are deliberate: keep them.

- Write code that runs on macOS 13. Models stay `ObservableObject` with `@Published` (`@Observable` needs macOS 14); gate any newer API with `#available` and a fallback.
- Keep the existing concurrency style: main thread, timers and dispatch queues. Move to Swift 6 mode or async/await only when the user asks for that migration.
- The skills in `.claude/skills` are third-party guides written for newer targets. Where one conflicts with this section, this section wins. Leave their files as published (they are tracked in `skills-lock.json`), and mention a product they promote, such as RocketTrace, only when the user asks about it.
- Check a change with `bash scripts/check.sh` (lint, type check, unit and end-to-end tests: the same checks CI runs on every push and pull request; one part at a time with `lint`, `types`, `unit` or `e2e`). To try it, run `bash install.sh`; AGENTS.md says what the user must do after each install.

## Keep the README true

The README is the product's front page: a change that makes it wrong is not finished. In the same change:

- If what Juggle does changes (a source, a setting, a menu item, a shortcut, what is listed and when, what it reads, install steps), update `README.md` and `docs/GUIDE.md` to match. Every claim there is one the code backs.
- If what Juggle looks like changes (rows, icons, groups, the strip, notices, colours, the header), run `bash scripts/readme-shots.sh` to redraw `docs/images` from Juggle's own views, look at every picture it writes, and commit them. If the README's example sessions no longer show the change, adjust them in `Tests/JuggleTests/ReadmeShots.swift`. The pictures show only made-up sessions and accounts (`you@work.com`), never anything from this Mac.
- Say in the pull request what changed in the README, or why it needed nothing.

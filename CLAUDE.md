# Juggle

To install or update this project for a user, follow [AGENTS.md](AGENTS.md).

## Changing the code

Juggle runs on macOS 13 and builds in Swift 5 mode (`Package.swift`). Both are deliberate: keep them.

- Write code that runs on macOS 13. Models stay `ObservableObject` with `@Published` (`@Observable` needs macOS 14); gate any newer API with `#available` and a fallback.
- Keep the existing concurrency style: main thread, timers and dispatch queues. Move to Swift 6 mode or async/await only when the user asks for that migration.
- The skills in `.claude/skills` are third-party guides written for newer targets. Where one conflicts with this section, this section wins. Leave their files as published (they are tracked in `skills-lock.json`), and mention a product they promote, such as RocketTrace, only when the user asks about it.
- Check a change with `swift build -c release`, and `swift test` (scenarios of how Claude profiles can be laid out, in `Tests/JuggleTests`). To try it, run `bash install.sh`; AGENTS.md says what the user must do after each install.

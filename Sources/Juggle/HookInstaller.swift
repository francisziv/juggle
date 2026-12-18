import Foundation

/// Adds the Juggle hook to Claude Code (and to Codex: `HookInstaller+Codex.swift`), from the app: what `install.sh`
/// does with `scripts/add_hooks.py`, for a copy of Juggle that came without the repository (the downloaded app) and
/// for the "Set Up Juggle" window.
///
/// It is a port of `add_hooks.py` and must stay one: the same config folders, in the same order; the same
/// entries for the same events in each `settings.json`; the same backup (`settings.json.bak`, only when a file
/// that exists is changed) and the same text written (`SettingsJSON` writes what Python's `json.dumps` does).
/// `HookInstallerTests` runs both on the same made-up folders and compares the files. A change to one is a
/// change to the other.
///
/// The one difference: a `settings.json` that is valid JSON but not something the hook can go in (a list at the
/// top, say) is left alone and reported as unreadable, where `add_hooks.py` stops with an error.
struct HookInstaller {
    /// The events the hook is added for (`EVENTS` in add_hooks.py).
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]
    /// Events only newer versions of Claude Code know, with the version that knows them for sure, in
    /// add_hooks.py's order (`NEWER_EVENTS`). One is added when the Claude Code here is at least that new, or when
    /// the settings file already uses it (an older Claude Code skips an event it does not know, with a warning).
    /// PermissionRequest names the exact call a permission prompt is about (the ask's words); PostToolUseFailure ends
    /// a call that failed (the activity's).
    static let newerEvents: [(event: String, since: [Int])] = [
        ("PermissionRequest", [2, 0, 45]), ("PostToolUseFailure", [2, 1, 119]),
        ("StopFailure", [2, 1, 267]), ("Interrupt", [2, 1, 335]),
    ]
    /// Events whose entry needs a matcher (`NEEDS_MATCHER`).
    static let needsMatcher: Set<String> = ["PreToolUse", "PostToolUse", "PermissionRequest", "PostToolUseFailure"]

    /// The home folder: the user's (`Config.home`), or a made-up one in the tests.
    let home: String

    /// Where the hook script goes, and the command every entry runs (`HOOK_CMD`).
    var hookCommand: String { join(home, ".claude/hooks/sessions-hook.sh") }

    /// Juggle's record of the Claude Code config folders it has seen in use (`Profiles`).
    var profilesFile: String { join(home, "Library/Application Support/Juggle/profiles.json") }

    // MARK: - The config folders

    /// `config_folders()`: ~/.claude, every config folder Juggle has seen in use (any name, anywhere), and each
    /// ~/.claude-<name> that is a config folder (it has settings or sessions). One entry per real folder.
    func configFolders() -> [String] {
        let fm = FileManager.default
        let main = join(home, ".claude")
        var candidates = [main]
        if let data = fm.contents(atPath: profilesFile),
           let list = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            for item in list {
                // (add_hooks.py stops at the first entry that is not an object.)
                guard let entry = item as? [String: Any] else { break }
                if entry["kind"] as? String == "cli", let real = entry["real"] as? String, !real.isEmpty {
                    candidates.append(Self.normalised(real))
                }
            }
        }
        let names = ((try? fm.contentsOfDirectory(atPath: home)) ?? []).filter { $0.hasPrefix(".claude-") }.sorted()
        candidates += names.map { join(home, $0) }

        var found: [String] = []
        var seen = Set<String>()
        for folder in candidates {
            let real = Self.resolved(folder)
            if seen.contains(real) || !isDirectory(folder) || (folder as NSString).lastPathComponent.contains("backup") {
                continue
            }
            if folder == main || fm.fileExists(atPath: join(folder, "settings.json")) || isDirectory(join(folder, "projects")) {
                seen.insert(real)
                found.append(folder)
            }
        }
        return found
    }

    // MARK: - One settings file

    /// What adding the hook to one `settings.json` did.
    enum Outcome: Equatable {
        /// Entries were added for these events, and the file written (its old self kept as settings.json.bak).
        case added([String])
        /// Every event already runs the hook: nothing written.
        case alreadySetUp
        /// Not JSON Juggle can add to: left as it is.
        case unreadable
    }

    /// `read()`: a missing or empty file is `{}`; one that is not valid JSON is nil.
    static func read(_ path: String) -> SettingsJSON? {
        guard let data = FileManager.default.contents(atPath: path) else {
            return FileManager.default.fileExists(atPath: path) ? nil : .object([])
        }
        // (Python's json refuses a file that starts with a byte-order mark; Swift would drop the mark.)
        guard !data.starts(with: [0xEF, 0xBB, 0xBF]), let text = String(data: data, encoding: .utf8) else { return nil }
        if text.isEmpty { return .object([]) }
        return try? SettingsJSON.parse(text)
    }

    /// `add()`: adds the hook to one settings file for every event that does not run it yet. `version` is the
    /// Claude Code version here, if known.
    func addClaudeCodeHooks(to path: String, version: [Int]?) -> Outcome {
        guard var settings = Self.read(path), case .object = settings else { return .unreadable }
        var hooks = settings["hooks"] ?? .object([])
        guard case .object = hooks else { return .unreadable }
        let newer = Self.newerEvents.filter { item in
            hooks[item.event] != nil || version.map { $0.lexicographicallyPrecedes(item.since) == false } == true
        }.map(\.event)

        var added: [String] = []
        for event in Self.events + newer {
            let groups = hooks[event] ?? .array([])
            guard case var .array(list) = groups, let runs = Self.runs(hookCommand, in: list) else { return .unreadable }
            if runs {
                hooks.set(event, groups)
                continue
            }
            var group = SettingsJSON.object([
                ("hooks", .array([.object([("type", .string("command")), ("command", .string(hookCommand)),
                                           ("timeout", .number("5"))])]))
            ])
            if Self.needsMatcher.contains(event) { group.set("matcher", .string("*")) }
            list.append(group)
            hooks.set(event, .array(list))
            added.append(event)
        }
        guard !added.isEmpty else { return .alreadySetUp }
        settings.set("hooks", hooks)
        do {
            try write(settings, to: path)
        } catch {
            return .unreadable
        }
        return .added(added)
    }

    /// `remove()`: takes the hook out of one settings file again. Whether the file changed.
    @discardableResult
    func removeClaudeCodeHooks(from path: String) -> Bool { removeHooks(running: hookCommand, from: path) }

    /// `remove()`: takes every entry that runs `command` out of one hooks file (Claude Code's settings.json or
    /// Codex's hooks.json), and any group or event left empty. Whether the file changed.
    func removeHooks(running command: String, from path: String) -> Bool {
        guard var settings = Self.read(path), case .object = settings, case var .object(events)? = settings["hooks"] else {
            return false
        }
        var changed = false
        var kept: [(key: String, value: SettingsJSON)] = []
        for (event, value) in events {
            guard case let .array(groups) = value else { return false }
            var left: [SettingsJSON] = []
            for var group in groups {
                guard case .object = group else { return false }
                guard case let .array(entries) = group["hooks"] ?? .array([]) else { return false }
                let others = entries.filter { entry in
                    if case .string(command)? = entry["command"] { return false }
                    return true
                }
                changed = changed || others.count != entries.count
                group.set("hooks", .array(others))
                if !others.isEmpty { left.append(group) }
            }
            if !left.isEmpty { kept.append((event, .array(left))) }
        }
        events = kept
        if events.isEmpty { settings.remove("hooks") } else { settings.set("hooks", .object(events)) }
        guard changed else { return false }
        try? write(settings, to: path)
        return true
    }

    /// Whether the hook runs for one event: any entry of any group runs `command`. Nil if the groups are not
    /// laid out as Claude Code lays them out.
    static func runs(_ command: String, in groups: [SettingsJSON]) -> Bool? {
        var found = false
        for group in groups {
            guard case .object = group, case let .array(entries) = group["hooks"] ?? .array([]) else { return nil }
            for entry in entries {
                guard case .object = entry else { return nil }
                if case .string(command)? = entry["command"] { found = true }
            }
        }
        return found
    }

    /// Writes a settings file as add_hooks.py does: its folder made if need be, a copy of the old file kept as
    /// settings.json.bak, then the file itself written over (in place, so a link stays a link).
    func write(_ settings: SettingsJSON, to path: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: path), let old = fm.contents(atPath: path) {
            let backup = (path as NSString).deletingPathExtension + ".json.bak"
            try old.write(to: URL(fileURLWithPath: backup))
            // (shutil.copy copies the permissions too.)
            if let mode = try? fm.attributesOfItem(atPath: path)[.posixPermissions] {
                try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: backup)
            }
        }
        guard let data = (settings.pythonText() + "\n").data(using: .utf8) else { return }
        try data.write(to: URL(fileURLWithPath: path))
    }

    // MARK: - Where things stand

    /// How one config folder stands.
    enum FolderState: Equatable {
        /// `outdated`: it runs the hook for every base event, but not for a newer one the Claude Code here knows
        /// (an Update adds it).
        case added, missing, outdated, unreadable
    }

    /// Each config folder and whether its settings run the hook for every event, and for each newer event that
    /// Claude Code `version` knows (when it is known: ask `claudeVersion()` off the main thread, once). The hook
    /// script itself must be in place too, or no folder counts as added.
    func status(version: [Int]? = nil) -> [(folder: String, state: FolderState)] {
        let script = FileManager.default.isExecutableFile(atPath: hookCommand)
        let newer = version.map { v in Self.newerEvents.filter { !v.lexicographicallyPrecedes($0.since) }.map(\.event) } ?? []
        return configFolders().map { folder in
            guard let settings = Self.read(join(folder, "settings.json")), case .object = settings else {
                return (folder, .unreadable)
            }
            let hooks = settings["hooks"] ?? .object([])
            func runs(_ events: [String]) -> Bool? {
                var all = true
                for event in events {
                    guard case let .array(groups) = hooks[event] ?? .array([]),
                          let runs = Self.runs(hookCommand, in: groups) else { return nil }
                    all = all && runs
                }
                return all
            }
            guard let base = runs(Self.events), let recent = runs(newer) else { return (folder, .unreadable) }
            guard base && script else { return (folder, .missing) }
            return (folder, recent ? .added : .outdated)
        }
    }

    // MARK: - Installing

    /// What installing did, folder by folder.
    struct Report: Equatable {
        var folders: [String] = []
        var outcomes: [String: Outcome] = [:]
        /// The hook script could not be put in place (not in this copy of Juggle, or not writable).
        var scriptMissing = false
    }

    /// What `install.sh` does for Claude Code: puts the hook script in ~/.claude/hooks (from `script`, the copy
    /// in the app's Resources) and adds the hook to every config folder's settings. Call it off the main thread:
    /// it may ask `claude` its version.
    func installClaudeCode(script: URL?, version: [Int]?) -> Report {
        var report = Report()
        let fm = FileManager.default
        let target = hookCommand
        try? fm.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if let script, let data = fm.contents(atPath: script.path) {
            do {
                try data.write(to: URL(fileURLWithPath: target))
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target)
            } catch {
                report.scriptMissing = true
            }
        } else if !fm.isExecutableFile(atPath: target) {
            report.scriptMissing = true
        }
        for folder in configFolders() {
            report.folders.append(folder)
            report.outcomes[folder] = addClaudeCodeHooks(to: join(folder, "settings.json"), version: version)
        }
        return report
    }

    // MARK: - Claude Code itself

    /// Where Claude Code's `claude` command usually is. An app started from the Finder gets a short PATH that
    /// has none of these, so they are looked in by name.
    func claudeCandidates(path: String?) -> [String] {
        let fromPath = (path ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map { join(String($0), "claude") }
        return fromPath + [
            join(home, ".local/bin/claude"), join(home, ".claude/local/claude"), "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude", join(home, ".npm-global/bin/claude"), join(home, ".bun/bin/claude"),
            join(home, ".volta/bin/claude"),
        ]
    }

    /// The `claude` command, if there is one.
    func claudeCommand(path: String? = ProcessInfo.processInfo.environment["PATH"]) -> String? {
        claudeCandidates(path: path).first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `claude_version()`: what `claude --version` says, as numbers. Takes up to 10 seconds: off the main thread.
    func claudeVersion() -> [Int]? {
        guard let command = claudeCommand() else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = ["--version"]
        // (An npm install of Claude Code is a script that needs node: look beside it first.)
        var env = ProcessInfo.processInfo.environment
        let folder = (command as NSString).deletingLastPathComponent
        env["PATH"] = [folder, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        process.environment = env
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let deadline = DispatchTime.now() + 10
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        if finished.wait(timeout: deadline) == .timedOut {
            process.terminate()
            return nil
        }
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return Self.version(in: text)
    }

    /// The first "1.2.3" in a text, as numbers.
    static func version(in text: String) -> [Int]? {
        guard let range = text.range(of: #"(\d+)\.(\d+)\.(\d+)"#, options: .regularExpression) else { return nil }
        return text[range].split(separator: ".").compactMap { Int($0) }
    }

    // MARK: - Paths

    func join(_ a: String, _ b: String) -> String { (a as NSString).appendingPathComponent(b) }

    func isDirectory(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    /// A path as Python's `Path()` writes it: no trailing slash, no doubled ones.
    private static func normalised(_ path: String) -> String {
        var p = path
        while p.contains("//") { p = p.replacingOccurrences(of: "//", with: "/") }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// `Path.resolve()`: links followed (and /private kept, unlike `URL.resolvingSymlinksInPath`).
    static func resolved(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }
}

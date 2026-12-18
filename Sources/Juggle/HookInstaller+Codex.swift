import Foundation

/// Codex's hook (spec §4): one `PermissionRequest` entry in ~/.codex/hooks.json, so a Codex session about to ask
/// for an approval tells Juggle. The Codex part of `scripts/add_hooks.py`, ported as exactly as the Claude Code
/// part (the contract at the top of that script): the same entry, only ever appended, the same backup, the same
/// text written. Nothing else in the file is touched, and never Codex's trust in it: Codex asks the user to
/// approve a new hook once, inside Codex (`/hooks`). Juggle only reads whether that happened.
extension HookInstaller {
    /// The events Codex's hook is added for (`CODEX_EVENTS`).
    static let codexEvents = ["PermissionRequest"]

    /// Codex's own folder (`CODEX_HOME` in add_hooks.py): Codex is installed when it exists.
    var codexHome: String { join(home, ".codex") }
    var codexHooksFile: String { join(codexHome, "hooks.json") }

    /// What Codex's entry runs (`CODEX_CMD`): the hook script, quoted for `sh -lc` as Python's `shlex.quote`
    /// quotes it, then ` codex` (the script then tells Juggle the event is Codex's).
    var codexCommand: String { Self.shellQuoted(hookCommand) + " codex" }

    /// `add_codex()`: appends Codex's entry for each event that does not run it yet. Nil when Codex is not
    /// installed (nothing is written then, as add_hooks.py writes nothing).
    @discardableResult
    func installCodexHook() -> Outcome? {
        guard isDirectory(codexHome) else { return nil }
        let path = codexHooksFile
        guard var settings = Self.read(path), case .object = settings else { return .unreadable }
        var hooks = settings["hooks"] ?? .object([])
        guard case .object = hooks else { return .unreadable }
        var added: [String] = []
        for event in Self.codexEvents {
            let groups = hooks[event] ?? .array([])
            guard case var .array(list) = groups, let runs = Self.runs(codexCommand, in: list) else { return .unreadable }
            if runs {
                hooks.set(event, groups)
                continue
            }
            // (No matcher: every tool. Appended after the user's own groups, never before: Codex keys a hook's
            // approval by its place in the file.)
            list.append(.object([
                ("hooks", .array([.object([("type", .string("command")), ("command", .string(codexCommand)),
                                           ("timeout", .number("5"))])])),
            ]))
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

    /// `--remove` for Codex: takes only Juggle's entry out of ~/.codex/hooks.json again. Whether the file changed.
    @discardableResult
    func removeCodexHook() -> Bool { removeHooks(running: codexCommand, from: codexHooksFile) }

    /// Codex is installed and its hooks file can be read, but Juggle's entry isn't in it (Codex came after the hooks
    /// were added, or they were added by an older Juggle): the checklist offers to add it.
    func codexHookMissing() -> Bool {
        guard isDirectory(codexHome), let settings = Self.read(codexHooksFile), case .object = settings else { return false }
        return codexHookPlace() == nil
    }

    // MARK: - Other hooks

    /// Whether ~/.codex/hooks.json has a `PermissionRequest` hook besides Juggle's. Codex runs every one, and one of
    /// them may answer the request itself (allow the call, so no one is asked): then Juggle can't tell whether you
    /// were asked, and says nothing. A file that can't be read counts as having one.
    func codexHasOtherPermissionHooks() -> Bool {
        guard let settings = Self.read(codexHooksFile), case .object = settings else { return true }
        guard let hooks = settings["hooks"] else { return false }
        guard case let .object(events) = hooks else { return true }
        for (event, value) in events where Self.codexEvents.contains(event) {
            guard case let .array(groups) = value else { return true }
            for group in groups {
                guard case let .array(entries)? = group["hooks"] else { return true }
                for entry in entries {
                    if case .string(codexCommand)? = entry["command"] { continue }
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Whether Codex trusts it

    /// Juggle's Codex entry is in ~/.codex/hooks.json but Codex has not been told to trust it yet: the checklist's
    /// second line, `Codex: type /hooks once to approve it`. False when Codex is not installed or the entry is not
    /// there.
    ///
    /// Codex keeps its trust in ~/.codex/config.toml, under `hooks.state."<hooks.json path>:<event>:<group>:<entry>"`,
    /// as a `trusted_hash` (the place in the file is the key; the hash is of the entry: `hook_key` and
    /// `hook_states_from_stack` in codex-rs/hooks, read at openai/codex 0663e03). Juggle only looks for that
    /// key with a `trusted_hash`, or `enabled = false` (the user turned it off in Codex: nothing to ask then). It
    /// never works out the hash and never writes the record.
    func codexHookAwaitingApproval() -> Bool {
        guard isDirectory(codexHome), let place = codexHookPlace() else { return false }
        let config = (try? String(contentsOfFile: join(codexHome, "config.toml"), encoding: .utf8)) ?? ""
        let files = [codexHooksFile, Self.resolved(codexHooksFile)]
        let keys = files.map { "\($0):\(Self.codexEventLabel(place.event)):\(place.group):\(place.entry)" }
        return !keys.contains { Self.codexState(of: $0, in: config) }
    }

    /// Where Juggle's entry sits in ~/.codex/hooks.json: its event, the group's place under it and the entry's
    /// place in that group (both from 0), if it is there.
    func codexHookPlace() -> (event: String, group: Int, entry: Int)? {
        guard let settings = Self.read(codexHooksFile), case let .object(events)? = settings["hooks"] else { return nil }
        for (event, value) in events where Self.codexEvents.contains(event) {
            guard case let .array(groups) = value else { continue }
            for (g, group) in groups.enumerated() {
                guard case let .array(entries)? = group["hooks"] else { continue }
                for (e, entry) in entries.enumerated() {
                    if case .string(codexCommand)? = entry["command"] { return (event, g, e) }
                }
            }
        }
        return nil
    }

    /// Codex's name for an event in its trust keys: `PermissionRequest` → `permission_request`.
    static func codexEventLabel(_ event: String) -> String {
        var label = ""
        for c in event {
            if c.isUppercase, !label.isEmpty { label += "_" }
            label += c.lowercased()
        }
        return label
    }

    /// Whether config.toml settles the hook with this key: a `trusted_hash`, or `enabled = false`. The key may be
    /// a table of its own (`[hooks.state."<key>"]` and the lines under it) or a line of the `[hooks.state]` table
    /// (`"<key>" = { trusted_hash = … }`, `"<key>".trusted_hash = …`).
    static func codexState(of key: String, in config: String) -> Bool {
        let lines = config.components(separatedBy: .newlines)
        // (Codex builds the key from where the hooks file is; its own tests also show a "file:" form.)
        let quoted = [key, "file:" + key].flatMap { ["\"\($0)\"", "'\($0)'"] }
        func settles(_ text: some StringProtocol) -> Bool {
            let flat = text.replacingOccurrences(of: " ", with: "")
            return flat.contains("trusted_hash=") || flat.contains("enabled=false")
        }
        for (i, line) in lines.enumerated() where quoted.contains(where: line.contains) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                // A table of its own: the lines under it, up to the next table.
                for next in lines[(i + 1)...] {
                    let body = next.trimmingCharacters(in: .whitespaces)
                    if body.hasPrefix("[") { break }
                    if !body.hasPrefix("#"), settles(body) { return true }
                }
            } else if let start = quoted.compactMap({ line.range(of: $0) }).first, settles(line[start.upperBound...]) {
                return true
            }
        }
        return false
    }

    /// Python's `shlex.quote`: as it is when it holds only safe characters, else in single quotes.
    static func shellQuoted(_ text: String) -> String {
        if text.isEmpty { return "''" }
        let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if text.allSatisfy(safe.contains) { return text }
        return "'" + text.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}

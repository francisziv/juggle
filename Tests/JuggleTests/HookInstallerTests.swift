import XCTest
@testable import Juggle

/// The hook installer is a port of scripts/add_hooks.py and must do exactly what it does. Every test runs in a
/// made-up home folder in the temporary folder; nothing here reads or writes the real ~/.claude.
final class HookInstallerTests: XCTestCase {
    var home = ""
    private var installer: HookInstaller { HookInstaller(home: home) }
    private var command: String { home + "/.claude/hooks/sessions-hook.sh" }

    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override func setUpWithError() throws {
        // (realpath: the temporary folder is reached through a link, /var → /private/var.)
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("juggle-hooks-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = URL(fileURLWithPath: base).resolvingSymlinksInPath().path
        if !home.hasPrefix("/private"), FileManager.default.fileExists(atPath: "/private" + home) { home = "/private" + home }
        XCTAssertTrue(home.contains("juggle-hooks-"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: home)
    }

    // MARK: - Building a home

    func folder(_ name: String) throws -> String {
        let path = home + "/" + name
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    func write(_ text: String, _ path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: false, encoding: .utf8)
    }

    func read(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }

    /// A home with every kind of config folder add_hooks.py tells apart, and Codex.
    func buildHome() throws {
        let fm = FileManager.default
        // ~/.claude, with settings of its own, another hook, text Python escapes, and a fraction.
        try write("""
        {"permissions": {"allow": ["Bash(npm test)"], "deny": []}, "model": "opus", "theme": "caf\\u00e9 ☕ / done",
         "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "/usr/local/bin/other"}]}],
                   "Interrupt": []},
         "cleanupPeriodDays": 30, "ratio": 1.50, "big": 1E2, "flags": [true, false, null], "empty": {}, "list": []}
        """, home + "/.claude/settings.json")
        // ~/.claude-work: a config folder with no settings yet (it has transcripts).
        _ = try folder(".claude-work/projects")
        // A backup folder, a folder that is not a config folder, a file, and a link to a folder already listed.
        try write("{}", home + "/.claude-backup/settings.json")
        _ = try folder(".claude-nothing")
        try write("not a folder", home + "/.claude-file")
        try fm.createSymbolicLink(atPath: home + "/.claude-same", withDestinationPath: home + "/.claude-work")
        // Not valid JSON; empty; already set up.
        try write("{\"hooks\": ", home + "/.claude-broken/settings.json")
        try write("", home + "/.claude-empty/settings.json")
        // A settings.json that is a link to a file elsewhere: it is written through, and stays a link.
        try write("{\"model\": \"sonnet\"}", home + "/shared/settings.json")
        _ = try folder(".claude-linked")
        try fm.createSymbolicLink(atPath: home + "/.claude-linked/settings.json", withDestinationPath: home + "/shared/settings.json")
        // A config folder Juggle saw in use elsewhere (CLAUDE_CONFIG_DIR), from its profiles.json.
        try write("{\"hooks\": {\"StopFailure\": []}}", home + "/elsewhere/cfg/settings.json")
        // Codex, with a hook of the user's own (it stays first: Codex keys a hook's approval by its place).
        try write("""
        {"hooks": {"PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "my-guard"}]}]},
         "note": "caf\\u00e9"}
        """, home + "/.codex/hooks.json")
        try write("""
        [{"kind": "desktop", "real": "\(home)/Library/Application Support/Claude", "path": "x", "lastSeen": 0},
         {"kind": "cli", "real": "\(home)/elsewhere/cfg/", "path": "x", "lastSeen": 0}]
        """, home + "/Library/Application Support/Juggle/profiles.json")
    }

    /// Every file under the home, by path: its text, or where a link points.
    func snapshot() throws -> [String: String] {
        var result: [String: String] = [:]
        let fm = FileManager.default
        guard let walker = fm.enumerator(atPath: home) else { return result }
        while let rel = walker.nextObject() as? String {
            let path = home + "/" + rel
            let attrs = try fm.attributesOfItem(atPath: path)
            if attrs[.type] as? FileAttributeType == .typeSymbolicLink {
                result[rel] = "link → " + (try fm.destinationOfSymbolicLink(atPath: path))
            } else if attrs[.type] as? FileAttributeType == .typeRegular {
                result[rel] = read(path) ?? "?"
            }
        }
        return result
    }

    // MARK: - The same as add_hooks.py

    /// Runs add_hooks.py on one made-up home and the Swift port on the same home built again, and compares every
    /// file. Python runs with HOME set to the made-up home and a made-up `claude` on its PATH.
    func testDoesExactlyWhatAddHooksDoes() throws {
        let python = "/usr/bin/python3"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: python), "no python3 here")
        for version in ["2.1.300", "2.1.400", "2.0.45", "2.1.118", "1.0.0"] {
            try buildHome()
            try write("#!/bin/sh\necho '\(version) (Claude Code)'\n", home + "/bin/claude")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/claude")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: python)
            p.arguments = ["-B", Self.repo.appendingPathComponent("scripts/add_hooks.py").path]
            p.environment = ["HOME": home, "PATH": home + "/bin:/usr/bin:/bin"]
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            XCTAssertEqual(p.terminationStatus, 0)
            let fromPython = try snapshot()

            try FileManager.default.removeItem(atPath: home)
            try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
            try buildHome()
            try write("#!/bin/sh\necho '\(version) (Claude Code)'\n", home + "/bin/claude")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/claude")
            for folder in installer.configFolders() {
                _ = installer.addClaudeCodeHooks(to: folder + "/settings.json", version: HookInstaller.version(in: version))
            }
            installer.installCodexHook()
            let fromSwift = try snapshot()

            XCTAssertEqual(fromSwift.keys.sorted(), fromPython.keys.sorted(), "Claude Code \(version)")
            for (path, text) in fromPython {
                XCTAssertEqual(fromSwift[path], text, "\(path), Claude Code \(version)")
            }
            try FileManager.default.removeItem(atPath: home)
            try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        }
    }

    /// The same for `--remove`.
    func testRemovesExactlyWhatAddHooksRemoves() throws {
        let python = "/usr/bin/python3"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: python), "no python3 here")
        func addThenRemove(swift: Bool) throws -> [String: String] {
            try buildHome()
            for folder in installer.configFolders() {
                _ = installer.addClaudeCodeHooks(to: folder + "/settings.json", version: [2, 1, 400])
            }
            installer.installCodexHook()
            if swift {
                for folder in installer.configFolders() { installer.removeClaudeCodeHooks(from: folder + "/settings.json") }
                installer.removeCodexHook()
            } else {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: python)
                p.arguments = ["-B", Self.repo.appendingPathComponent("scripts/add_hooks.py").path, "--remove"]
                p.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
                p.standardOutput = FileHandle.nullDevice
                try p.run()
                p.waitUntilExit()
            }
            let result = try snapshot()
            try FileManager.default.removeItem(atPath: home)
            try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
            return result
        }
        let fromPython = try addThenRemove(swift: false)
        let fromSwift = try addThenRemove(swift: true)
        XCTAssertEqual(fromSwift, fromPython)
    }

    // MARK: - The rules, one by one

    func testFindsTheConfigFoldersInAddHooksOrder() throws {
        try buildHome()
        XCTAssertEqual(installer.configFolders(), [
            home + "/.claude", home + "/elsewhere/cfg", home + "/.claude-broken", home + "/.claude-empty",
            home + "/.claude-linked", home + "/.claude-same",
        ])
    }

    func testAddsEachEventOnceWithItsMatcherAndKeepsABackup() throws {
        _ = try folder(".claude")
        let path = home + "/.claude/settings.json"
        try write("{\"model\": \"opus\"}", path)
        XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: nil), .added(HookInstaller.events))
        XCTAssertEqual(read(path + ".bak"), "{\"model\": \"opus\"}")
        let settings = try SettingsJSON.parse(XCTUnwrap(read(path)))
        XCTAssertEqual(settings.keys, ["model", "hooks"])
        XCTAssertEqual(settings["hooks"]?.keys, HookInstaller.events)
        let pre = settings["hooks"]?["PreToolUse"]
        guard case let .array(groups)? = pre, case let .object(group)? = groups.first else { return XCTFail("no group") }
        XCTAssertEqual(group.map(\.key), ["hooks", "matcher"])
        XCTAssertEqual(settings["hooks"]?["Stop"], .array([.object([("hooks", .array([.object([
            ("type", .string("command")), ("command", .string(command)), ("timeout", .number("5")),
        ])]))])]))

        // A second run adds nothing and writes nothing.
        try write("{}", path + ".bak")
        XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: nil), .alreadySetUp)
        XCTAssertEqual(read(path + ".bak"), "{}")
    }

    func testNewerEventsOnlyForANewEnoughClaudeCodeOrWhenAlreadyUsed() throws {
        let path = home + "/.claude/settings.json"
        XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: [2, 0, 44]), .added(HookInstaller.events))
        XCTAssertNil(read(path + ".bak"), "no backup of a file that was not there")
        XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: [2, 1, 118]), .added(["PermissionRequest"]))
        XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: [2, 1, 267]), .added(["PostToolUseFailure", "StopFailure"]))
        XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: [2, 2, 0]), .added(["Interrupt"]))
        let other = home + "/.claude-x/settings.json"
        try write("{\"hooks\": {\"Interrupt\": []}}", other)
        XCTAssertEqual(installer.addClaudeCodeHooks(to: other, version: nil), .added(HookInstaller.events + ["Interrupt"]))
    }

    func testLeavesAFileItCannotReadAlone() throws {
        let path = home + "/.claude/settings.json"
        for text in ["{\"hooks\": ", "[1, 2]", "{\"hooks\": []}", "{\"hooks\": {\"Stop\": {}}}", "\u{FEFF}{}"] {
            try write(text, path)
            XCTAssertEqual(installer.addClaudeCodeHooks(to: path, version: nil), .unreadable, text)
            XCTAssertEqual(FileManager.default.contents(atPath: path), Data(text.utf8), "left as it was")
        }
    }

    func testStatusSaysWhichFoldersHaveTheHook() throws {
        _ = try folder(".claude")
        _ = try folder(".claude-work/projects")
        try write("{\"hooks\": ", home + "/.claude-zzz/settings.json")
        XCTAssertEqual(installer.status().map(\.state), [.missing, .missing, .unreadable])

        let report = installer.installClaudeCode(script: Self.repo.appendingPathComponent("scripts/sessions-hook.sh"), version: nil)
        XCTAssertFalse(report.scriptMissing)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: command))
        XCTAssertEqual(read(command), read(Self.repo.appendingPathComponent("scripts/sessions-hook.sh").path))
        XCTAssertEqual(report.outcomes[home + "/.claude"], .added(HookInstaller.events))
        XCTAssertEqual(report.outcomes[home + "/.claude-zzz"], .unreadable)
        XCTAssertEqual(installer.status().map(\.state), [.added, .added, .unreadable])

        // Without the script in place, no folder counts as set up.
        try FileManager.default.removeItem(atPath: command)
        XCTAssertEqual(installer.status().map(\.state), [.missing, .missing, .unreadable])
    }

    /// Added by an older install, then Claude Code was updated: the folder is out of date until the newer events
    /// it knows are added (Update), and up to date with a Claude Code too old to know them.
    func testStatusSaysWhenNewerEventsAreMissing() throws {
        _ = try folder(".claude")
        _ = installer.installClaudeCode(script: Self.repo.appendingPathComponent("scripts/sessions-hook.sh"), version: nil)
        XCTAssertEqual(installer.status().map(\.state), [.added])
        XCTAssertEqual(installer.status(version: [2, 0, 10]).map(\.state), [.added])
        XCTAssertEqual(installer.status(version: [2, 1, 200]).map(\.state), [.outdated])
        _ = installer.installClaudeCode(script: nil, version: [2, 1, 200])
        XCTAssertEqual(installer.status(version: [2, 1, 200]).map(\.state), [.added])
        XCTAssertEqual(installer.status(version: [2, 2, 0]).map(\.state), [.outdated])
    }

    func testInstallsWhenThereIsNoClaudeFolderYet() {
        let report = installer.installClaudeCode(script: Self.repo.appendingPathComponent("scripts/sessions-hook.sh"), version: nil)
        XCTAssertEqual(report.folders, [home + "/.claude"])
        XCTAssertEqual(installer.status().map(\.state), [.added])
    }

    func testReadsClaudeCodesVersion() {
        XCTAssertEqual(HookInstaller.version(in: "2.1.335 (Claude Code)\n"), [2, 1, 335])
        XCTAssertNil(HookInstaller.version(in: "command not found"))
    }

}

/// Reading and writing settings.json the way Python's json module does.
final class SettingsJSONTests: XCTestCase {
    func testWritesWhatPythonWrites() throws {
        let value = try SettingsJSON.parse("""
        {"b": 1, "a": [], "c": {}, "d": [1, {"x": null}], "e": "é/\\"\\n\\u0001😀\\u007f", "f": -0, "g": 2.50, "h": 1e2, "b": 3}
        """)
        XCTAssertEqual(value.pythonText(), """
        {
          "b": 3,
          "a": [],
          "c": {},
          "d": [
            1,
            {
              "x": null
            }
          ],
          "e": "\\u00e9/\\"\\n\\u0001\\ud83d\\ude00\\u007f",
          "f": 0,
          "g": 2.5,
          "h": 100.0
        }
        """)
    }

    func testRefusesWhatPythonRefuses() {
        for text in ["", "{", "{\"a\": 1,}", "[1 2]", "{'a': 1}", "01", "1.", "\"a\nb\"", "tru", "{} {}"] {
            XCTAssertThrowsError(try SettingsJSON.parse(text), text)
        }
    }

    func testKeepsSurrogatePairsWhole() throws {
        XCTAssertEqual(try SettingsJSON.parse("\"\\ud83d\\ude00\""), .string("😀"))
    }
}

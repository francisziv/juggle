import XCTest
@testable import Juggle

/// Codex's hook, from the app (`HookInstaller+Codex.swift`), against scripts/add_hooks.py. Everything runs in a
/// made-up home folder in the temporary folder; nothing here reads or writes the real ~/.codex or ~/.claude.
final class HookInstallerCodexTests: XCTestCase {
    private var home = ""
    private var installer: HookInstaller { HookInstaller(home: home) }
    private var codexCommand: String { home + "/.claude/hooks/sessions-hook.sh codex" }
    private static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override func setUpWithError() throws {
        try makeHome(named: "juggle-codex-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: home)
    }

    private func makeHome(named name: String) throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(name).path
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = URL(fileURLWithPath: base).resolvingSymlinksInPath().path
        if !home.hasPrefix("/private"), FileManager.default.fileExists(atPath: "/private" + home) { home = "/private" + home }
        XCTAssertTrue(home.contains("juggle-codex-"))
    }

    private func write(_ text: String, _ path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: false, encoding: .utf8)
    }

    private func read(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }

    /// Runs add_hooks.py with HOME set to the made-up home and no `claude` on the PATH.
    private func runPython(_ args: [String] = []) throws {
        let python = "/usr/bin/python3"
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: python), "no python3 here")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["-I", Self.repo.appendingPathComponent("scripts/add_hooks.py").path] + args
        p.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
    }

    /// The text of ~/.codex/hooks.json and its backup after `body` ran on a fresh ~/.codex holding `start`.
    private func codexFiles(start: String?, _ body: () throws -> Void) throws -> [String?] {
        try? FileManager.default.removeItem(atPath: home + "/.codex")
        try FileManager.default.createDirectory(atPath: home + "/.codex", withIntermediateDirectories: true)
        if let start { try write(start, home + "/.codex/hooks.json") }
        try body()
        return [read(home + "/.codex/hooks.json"), read(home + "/.codex/hooks.json.bak")]
    }

    // MARK: - The same as add_hooks.py

    private static let starts: [String?] = [
        nil, "", "{}",
        #"{"hooks": {"PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "my-guard"}]}]}, "x": 1.50}"#,
        #"{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "other"}]}]}, "name": "caf\u00e9 ☕"}"#,
        "{ not json",
    ]

    func testWritesExactlyWhatAddHooksWrites() throws {
        for start in Self.starts {
            let python = try codexFiles(start: start) { try runPython() }
            let swift = try codexFiles(start: start) { installer.installCodexHook() }
            XCTAssertEqual(swift, python, start ?? "no file")
            // A second run adds nothing.
            let again = try codexFiles(start: python[0]) { installer.installCodexHook() }
            XCTAssertEqual(again[0], python[0], start ?? "no file")
        }
    }

    func testRemovesExactlyWhatAddHooksRemoves() throws {
        for start in Self.starts {
            let python = try codexFiles(start: start) {
                installer.installCodexHook()
                try runPython(["--remove"])
            }
            let swift = try codexFiles(start: start) {
                installer.installCodexHook()
                installer.removeCodexHook()
            }
            XCTAssertEqual(swift, python, start ?? "no file")
        }
    }

    /// A home whose path needs quoting for `sh -lc`: both quote it the same way.
    func testQuotesAHomeWithASpaceAsAddHooksDoes() throws {
        try? FileManager.default.removeItem(atPath: home)
        try makeHome(named: "juggle-codex-\(UUID().uuidString) it's mine")
        let python = try codexFiles(start: nil) { try runPython() }
        let swift = try codexFiles(start: nil) { installer.installCodexHook() }
        XCTAssertEqual(swift, python)
        XCTAssertTrue(installer.codexCommand.hasPrefix("'"), installer.codexCommand)
        XCTAssertTrue(python[0]?.contains("it'\\\"'\\\"'s mine") == true, python[0] ?? "")
    }

    // MARK: - The rules

    func testNothingIsWrittenWithoutCodex() {
        XCTAssertNil(installer.installCodexHook())
        XCTAssertFalse(FileManager.default.fileExists(atPath: home + "/.codex"))
        XCTAssertFalse(installer.codexHookAwaitingApproval())
    }

    func testAppendsAfterTheUsersOwnAndNeverWritesTrust() throws {
        try write(#"{"hooks": {"PermissionRequest": [{"hooks": [{"type": "command", "command": "my-guard"}]}]}}"#,
                  home + "/.codex/hooks.json")
        XCTAssertEqual(installer.installCodexHook(), .added(["PermissionRequest"]))
        XCTAssertEqual(installer.installCodexHook(), .alreadySetUp)
        let place = try XCTUnwrap(installer.codexHookPlace())
        XCTAssertEqual(place.event, "PermissionRequest")
        XCTAssertEqual(place.group, 1)
        XCTAssertEqual(place.entry, 0)
        let text = try XCTUnwrap(read(home + "/.codex/hooks.json"))
        XCTAssertTrue(text.contains(codexCommand))
        XCTAssertFalse(text.contains("matcher"))
        XCTAssertFalse(text.contains("trusted"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: home + "/.codex/config.toml"))
    }

    func testLeavesAFileItCannotReadAlone() throws {
        for text in ["{ not json", "[1]", #"{"hooks": []}"#, #"{"hooks": {"PermissionRequest": {}}}"#] {
            try write(text, home + "/.codex/hooks.json")
            XCTAssertEqual(installer.installCodexHook(), .unreadable, text)
            XCTAssertEqual(read(home + "/.codex/hooks.json"), text)
        }
    }

    // MARK: - Whether Codex trusts it

    func testAwaitsApprovalUntilCodexRecordsTrustForItsPlace() throws {
        try write(#"{"hooks": {"PermissionRequest": [{"hooks": [{"type": "command", "command": "my-guard"}]}]}}"#,
                  home + "/.codex/hooks.json")
        XCTAssertFalse(installer.codexHookAwaitingApproval(), "not written yet")
        installer.installCodexHook()
        XCTAssertTrue(installer.codexHookAwaitingApproval(), "no config.toml")

        let mine = home + "/.codex/hooks.json:permission_request:0:0"
        let ours = home + "/.codex/hooks.json:permission_request:1:0"
        // Trust for the user's own hook says nothing about Juggle's.
        try write("""
        model = "gpt-5"

        [hooks.state."\(mine)"]
        trusted_hash = "sha256:aaaa"

        [hooks.state."\(ours)"]
        enabled = true

        [projects."/Users/you/code"]
        trust_level = "trusted"
        """, home + "/.codex/config.toml")
        XCTAssertTrue(installer.codexHookAwaitingApproval())

        // Approved with /hooks: Codex writes its hash under Juggle's key.
        try write("""
        [hooks.state."\(mine)"]
        trusted_hash = "sha256:aaaa"

        [hooks.state."\(ours)"]
        enabled = true
        trusted_hash = "sha256:bbbb"
        """, home + "/.codex/config.toml")
        XCTAssertFalse(installer.codexHookAwaitingApproval())
    }

    func testReadsTrustWrittenAsALineOfTheStateTable() {
        let key = "/h/.codex/hooks.json:permission_request:1:0"
        XCTAssertTrue(HookInstaller.codexState(of: key, in: """
        [hooks.state]
        "\(key)" = { trusted_hash = "sha256:bbbb" }
        """))
        XCTAssertTrue(HookInstaller.codexState(of: key, in: "[hooks]\nstate.\"\(key)\".trusted_hash = \"sha256:b\""))
        XCTAssertTrue(HookInstaller.codexState(of: key, in: "[hooks.state.\"\(key)\"]\nenabled = false"), "turned off in Codex")
        XCTAssertTrue(HookInstaller.codexState(of: key, in: "[hooks.state.\"file:\(key)\"]\ntrusted_hash = \"sha256:b\""))
        // Another key's line, a comment, or a key with more after it settle nothing.
        XCTAssertFalse(HookInstaller.codexState(of: key, in: """
        [hooks.state]
        "\(key)" = { enabled = true }
        "/h/.codex/hooks.json:permission_request:0:0" = { trusted_hash = "sha256:aaaa" }
        """))
        XCTAssertFalse(HookInstaller.codexState(of: key, in: "[hooks.state.\"\(key)\"]\n# trusted_hash = \"x\""))
        XCTAssertFalse(HookInstaller.codexState(of: key, in: "[hooks.state.\"\(key)0\"]\ntrusted_hash = \"x\""))
    }

    /// Codex runs every PermissionRequest hook, and another one may allow the call with no one asked: then Juggle
    /// takes no Codex request as a question for you (no false "Needs you", however long the call runs).
    func testAnotherPermissionHookMeansCodexRequestsAreNotTakenAsQuestions() throws {
        XCTAssertFalse(installer.codexHasOtherPermissionHooks()) // no file: nothing else runs
        try FileManager.default.createDirectory(atPath: installer.codexHome, withIntermediateDirectories: true)
        installer.installCodexHook()
        XCTAssertFalse(installer.codexHasOtherPermissionHooks()) // only Juggle's
        try write(#"{"hooks": {"PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "my-guard"}]}]}}"#,
                  installer.codexHooksFile)
        installer.installCodexHook()
        XCTAssertNotNil(installer.codexHookPlace())
        XCTAssertTrue(installer.codexHasOtherPermissionHooks())
        // Another event's hooks don't answer approvals.
        try write(#"{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "notify-me"}]}]}}"#, installer.codexHooksFile)
        XCTAssertFalse(installer.codexHasOtherPermissionHooks())
        // A file that can't be read: it may hold one.
        try write("{not json", installer.codexHooksFile)
        XCTAssertTrue(installer.codexHasOtherPermissionHooks())
    }

    /// Codex installed after the hooks were added: its entry is missing until an Update adds it.
    func testSaysWhenCodexsEntryIsMissing() throws {
        XCTAssertFalse(installer.codexHookMissing()) // no Codex
        try FileManager.default.createDirectory(atPath: installer.codexHome, withIntermediateDirectories: true)
        XCTAssertTrue(installer.codexHookMissing())
        installer.installCodexHook()
        XCTAssertFalse(installer.codexHookMissing())
        try write("{not json", installer.codexHooksFile)
        XCTAssertFalse(installer.codexHookMissing(), "a file it can't read is left alone, and not offered again and again")
    }

    func testNamesEventsAsCodexDoes() {
        XCTAssertEqual(HookInstaller.codexEventLabel("PermissionRequest"), "permission_request")
        XCTAssertEqual(HookInstaller.codexEventLabel("PreToolUse"), "pre_tool_use")
    }

    func testQuotesAsShlexDoes() {
        XCTAssertEqual(HookInstaller.shellQuoted("/Users/you/.claude/hooks/sessions-hook.sh"), "/Users/you/.claude/hooks/sessions-hook.sh")
        XCTAssertEqual(HookInstaller.shellQuoted("/Users/you me/x"), "'/Users/you me/x'")
        XCTAssertEqual(HookInstaller.shellQuoted("it's"), "'it'\"'\"'s'")
        XCTAssertEqual(HookInstaller.shellQuoted(""), "''")
    }
}

/// The checklist's hooks row worked out from what the installer really wrote in a made-up home: ticked once
/// Claude Code's hooks are in, with Codex's `/hooks` line until Codex trusts its entry.
final class SetupCodexLineTests: XCTestCase {
    func testTheHooksRowAsksForHooksUntilCodexTrustsTheEntry() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("juggle-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appendingPathComponent(".codex"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        var home = base.resolvingSymlinksInPath().path
        if !home.hasPrefix("/private"), FileManager.default.fileExists(atPath: "/private" + home) { home = "/private" + home }
        let installer = HookInstaller(home: home)
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/sessions-hook.sh")

        func row() -> SetupRow {
            var f = SetupFacts(home: home)
            f.hooks.folders = installer.status()
            f.hooks.codexAwaitingApproval = installer.codexHookAwaitingApproval()
            return SetupWording.hooksRow(f)
        }
        XCTAssertEqual(row().button, "Install")
        XCTAssertNil(row().ask)

        _ = installer.installClaudeCode(script: script, version: [2, 1, 400])
        XCTAssertEqual(installer.installCodexHook(), .added(["PermissionRequest"]))
        XCTAssertEqual(row().state, .done)
        XCTAssertEqual(row().detail, "Added to ~/.claude")
        XCTAssertEqual(row().ask, SetupWording.codexAsk)

        // The user types /hooks in Codex, and Codex records its trust under the entry's place.
        try "[hooks.state.\"\(home)/.codex/hooks.json:permission_request:0:0\"]\ntrusted_hash = \"sha256:0\"\n"
            .write(toFile: home + "/.codex/config.toml", atomically: true, encoding: .utf8)
        XCTAssertEqual(row().state, .done)
        XCTAssertNil(row().ask)
        XCTAssertEqual(row().detail, "In ~/.claude")
    }
}

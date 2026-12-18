import XCTest

/// scripts/add_hooks.py, run only against a throwaway home folder (HOME and PATH replaced, a made-up
/// `claude` that answers with a version): it never sees the real ~/.claude or ~/.codex.
final class AddHooksTests: XCTestCase {
    private var home: URL!
    private static let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("scripts/add_hooks.py")

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("juggle-hooks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    /// Runs the script in the throwaway home, with a `claude` of this version (nil: none on the PATH).
    @discardableResult private func run(claude version: String?, _ args: [String] = []) throws -> String {
        let bin = home.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let fake = bin.appendingPathComponent("claude")
        try? FileManager.default.removeItem(at: fake)
        if let version {
            try "#!/bin/sh\necho '\(version) (Claude Code)'\n".write(to: fake, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = ["-I", Self.script.path] + args
        p.environment = ["HOME": home.path, "PATH": bin.path + ":/usr/bin:/bin"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        try p.run()
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(p.terminationStatus, 0, text)
        return text
    }

    private func json(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: home.appendingPathComponent(path))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func events(_ path: String) throws -> Set<String> {
        Set(try XCTUnwrap(json(path)["hooks"] as? [String: Any]).keys)
    }

    private var hookCommand: String { home.appendingPathComponent(".claude/hooks/sessions-hook.sh").path }

    func testAnOlderClaudeCodeGetsNoEventItDoesNotKnow() throws {
        try run(claude: "2.0.44")
        let names = try events(".claude/settings.json")
        XCTAssertFalse(names.contains("PermissionRequest"))
        XCTAssertFalse(names.contains("PostToolUseFailure"))
        XCTAssertTrue(names.isSuperset(of: ["SessionStart", "PreToolUse", "PostToolUse", "Notification", "Stop"]))
    }

    func testANewerClaudeCodeGetsPermissionRequestWithAMatcher() throws {
        try run(claude: "2.1.120")
        let hooks = try XCTUnwrap(json(".claude/settings.json")["hooks"] as? [String: [[String: Any]]])
        let group = try XCTUnwrap(hooks["PermissionRequest"]?.first)
        XCTAssertEqual(group["matcher"] as? String, "*")
        let hook = try XCTUnwrap((group["hooks"] as? [[String: Any]])?.first)
        XCTAssertEqual(hook["command"] as? String, hookCommand)
        XCTAssertNotNil(hooks["PostToolUseFailure"])
        XCTAssertNil(hooks["Interrupt"])
    }

    func testCodexIsLeftAloneWhenItIsNotInstalled() throws {
        try run(claude: nil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent(".codex").path))
    }

    func testCodexGetsItsOwnHookAppendedAndNoTrust() throws {
        let codex = home.appendingPathComponent(".codex")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        // The user's own hook comes first and stays first (Codex keys a hook's approval by its place).
        let mine = #"{"hooks": {"PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "my-guard"}]}]}}"#
        try mine.write(to: codex.appendingPathComponent("hooks.json"), atomically: true, encoding: .utf8)
        let said = try run(claude: nil)
        XCTAssertTrue(said.contains("/hooks"), said)
        let groups = try XCTUnwrap((json(".codex/hooks.json")["hooks"] as? [String: [[String: Any]]])?["PermissionRequest"])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual((groups[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String, "my-guard")
        XCTAssertNil(groups[1]["matcher"])
        let ours = try XCTUnwrap((groups[1]["hooks"] as? [[String: Any]])?.first)
        XCTAssertEqual(ours["command"] as? String, hookCommand + " codex")
        XCTAssertEqual(ours["type"] as? String, "command")
        XCTAssertEqual(ours["timeout"] as? Int, 5)
        let text = try String(contentsOf: codex.appendingPathComponent("hooks.json"))
        XCTAssertFalse(text.contains("trusted"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: codex.appendingPathComponent("hooks.json.bak").path))

        // Again: nothing added twice. Then --remove takes out only ours.
        try run(claude: nil)
        XCTAssertEqual((try json(".codex/hooks.json")["hooks"] as? [String: [[String: Any]]])?["PermissionRequest"]?.count, 2)
        try run(claude: nil, ["--remove"])
        let left = try XCTUnwrap((json(".codex/hooks.json")["hooks"] as? [String: [[String: Any]]])?["PermissionRequest"])
        XCTAssertEqual(left.count, 1)
        XCTAssertEqual((left[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String, "my-guard")
    }

    func testAnUnreadableCodexFileIsLeftAsItIs() throws {
        let codex = home.appendingPathComponent(".codex")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        try "{ not json".write(to: codex.appendingPathComponent("hooks.json"), atomically: true, encoding: .utf8)
        let said = try run(claude: nil)
        XCTAssertTrue(said.contains("not valid JSON"), said)
        XCTAssertEqual(try String(contentsOf: codex.appendingPathComponent("hooks.json")), "{ not json")
    }
}

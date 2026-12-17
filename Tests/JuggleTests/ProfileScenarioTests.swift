import XCTest
@testable import Juggle

/// The ways Claude can be laid out on a Mac, each built in a throwaway home folder: Juggle must find every
/// profile from what runs and what is in a folder, never from its name, and count a folder reached by two
/// paths once.
final class ProfileScenarioTests: XCTestCase {
    private var home = ""
    private var support: String { home + "/Library/Application Support" }
    private var listFile: URL { URL(fileURLWithPath: home + "/juggle-profiles.json") }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("juggle-scenario-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: home)
    }

    // MARK: - Building a layout

    /// A desktop app data folder, as the app leaves one (with its session records).
    @discardableResult
    private func desktopFolder(_ path: String) throws -> String {
        try FileManager.default.createDirectory(atPath: path + "/claude-code-sessions", withIntermediateDirectories: true)
        return path
    }

    /// A Claude Code config folder, as Claude Code leaves one (with its transcripts).
    @discardableResult
    private func cliFolder(_ path: String) throws -> String {
        try FileManager.default.createDirectory(atPath: path + "/projects", withIntermediateDirectories: true)
        return path
    }

    private func link(_ path: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: target)
    }

    private func profiles() -> Profiles { Profiles(home: home, file: listFile) }

    private func copy(_ dataFolder: String?) -> Profiles.RunningProcess {
        Profiles.RunningProcess(executable: "/Applications/Claude.app/Contents/MacOS/Claude",
                                arguments: dataFolder.map { ["--user-data-dir=\($0)"] } ?? [], environment: [:],
                                isDesktopApp: true)
    }

    private func claude(configDir: String?, executable: String = "/Users/someone/.local/bin/claude") -> Profiles.RunningProcess {
        Profiles.RunningProcess(executable: executable, arguments: [],
                                environment: configDir.map { ["CLAUDE_CONFIG_DIR": $0] } ?? [:])
    }

    private func real(_ path: String) -> String { Profiles.real(path) }

    // MARK: - Scenarios

    func testPlainSetup() throws {
        try desktopFolder(support + "/Claude")
        try cliFolder(home + "/.claude")
        let p = profiles()
        XCTAssertEqual(p.desktopFolders(), [real(support + "/Claude")])
        XCTAssertEqual(p.cliFolders(), [real(home + "/.claude")])
        // The default config folder keeps its account in the home folder.
        XCTAssertEqual(p.accountFiles(ofConfigDir: real(home + "/.claude")),
                       [real(home + "/.claude") + "/.claude.json", home + "/.claude.json"])
    }

    func testSecondCopyStartedWithAFolderOfAnyName() throws {
        try desktopFolder(support + "/Claude")
        let work = try desktopFolder(home + "/stuff/work profile")
        let p = profiles()
        XCTAssertFalse(p.desktopFolders().contains(real(work)), "a folder nothing ran from is not a profile")
        p.saw([copy(work)])
        XCTAssertTrue(p.desktopFolders().contains(real(work)))
        XCTAssertEqual(p.launchPath(ofDesktop: real(work)), work, "started again the way it was started")
    }

    func testDefaultFolderIsALink() throws {
        let a = try desktopFolder(support + "/Claude-a")
        try link(support + "/Claude", to: a)
        let p = profiles()
        XCTAssertEqual(p.desktopFolders(), [real(a)], "the link and its folder are one profile")
        XCTAssertEqual(p.defaultDesktop, real(a))
        // Started from the Dock (no flag) and by a script on the folder's own name: the same folder, twice.
        let started = [nil, a].map { Profiles.dataFolder(arguments: copy($0).arguments) ?? p.desktopDefaultPath }
        XCTAssertEqual(Profiles.sharedFolders(started), [real(a)])
    }

    func testLinkToARenamedFolder() throws {
        let ws = try desktopFolder(support + "/Claude-ws")
        try link(support + "/Claude-Second", to: ws)
        let p = profiles()
        p.saw([copy(support + "/Claude-Second")])
        XCTAssertEqual(p.desktopFolders().filter { $0 != p.defaultDesktop }, [real(ws)], "the link and its folder are one profile")
        XCTAssertEqual(p.launchPath(ofDesktop: real(ws)), support + "/Claude-Second", "started again the way it was")
    }

    func testSameFolderOpenedTwice() throws {
        let x = try desktopFolder(support + "/Claude-x")
        let y = try desktopFolder(support + "/Claude-y")
        try link(support + "/Claude-x-link", to: x)
        // The same folder reached by a link, a trailing slash or "..": still one folder, shared.
        XCTAssertEqual(Profiles.sharedFolders([support + "/Claude-x-link", x + "/"]), [real(x)])
        XCTAssertEqual(Profiles.sharedFolders([support + "/Claude-y/../Claude-x", x]), [real(x)])
        XCTAssertEqual(Profiles.sharedFolders([x, y]), [])
    }

    func testFolderOutsideApplicationSupportWithAnOddName() throws {
        let odd = try desktopFolder(home + "/x/Cla-de")
        let p = profiles()
        XCTAssertFalse(p.desktopFolders().contains(real(odd)))
        p.saw([copy(odd)])
        XCTAssertTrue(p.desktopFolders().contains(real(odd)))
        p.save()
        XCTAssertTrue(profiles().desktopFolders().contains(real(odd)), "remembered after a restart")
    }

    func testAFolderThatIsGoneIsForgotten() throws {
        let odd = try desktopFolder(home + "/y")
        let p = profiles()
        p.saw([copy(odd)])
        p.save()
        try FileManager.default.removeItem(atPath: odd)
        XCTAssertFalse(profiles().desktopFolders().contains(real(odd)))
    }

    func testCLIFolderOutsideDotClaude() throws {
        try cliFolder(home + "/.claude")
        let cfg = try cliFolder(home + "/work/claude config")
        let other = try cliFolder(home + "/work/not claude's")
        let p = profiles()
        XCTAssertEqual(p.cliFolders(), [real(home + "/.claude")])
        p.saw([claude(configDir: cfg), claude(configDir: nil), claude(configDir: other, executable: "/usr/bin/notclaude")])
        XCTAssertEqual(Set(p.cliFolders()), [real(home + "/.claude"), real(cfg)], "a process that isn't Claude Code says nothing")
        XCTAssertEqual(p.accountFiles(ofConfigDir: real(cfg)), [real(cfg) + "/.claude.json"], "its account is in it")
    }

    func testCLIFoldersSharingFilesByLinks() throws {
        let main = try cliFolder(home + "/.claude")
        FileManager.default.createFile(atPath: main + "/settings.json", contents: Data("{}".utf8))
        let a = try cliFolder(home + "/.claude-a")
        try link(a + "/settings.json", to: main + "/settings.json")
        try link(home + "/.claude-b", to: a)
        let p = profiles()
        XCTAssertEqual(Set(p.cliFolders()), [real(main), real(a)], "a shared file doesn't merge two folders; a linked folder is one")
    }

    func testBackupsAndSettingsOnlyFoldersAreNotProfiles() throws {
        try cliFolder(home + "/.claude")
        try cliFolder(home + "/.claude-profile-backups/2026-12-01")
        try desktopFolder(support + "/Claude")
        try FileManager.default.createDirectory(atPath: support + "/Claude-3p", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: support + "/Claude-3p/claude_desktop_config.json", contents: Data("{}".utf8))
        let p = profiles()
        XCTAssertEqual(p.cliFolders(), [real(home + "/.claude")])
        XCTAssertEqual(p.desktopFolders(), [real(support + "/Claude")])
    }

    func testStartingFlag() {
        XCTAssertEqual(Profiles.dataFolder(arguments: ["--user-data-dir=/a b/c"]), "/a b/c")
        XCTAssertNil(Profiles.dataFolder(arguments: ["--user-data-dir="]))
        XCTAssertNil(Profiles.dataFolder(arguments: ["--other"]))
    }
}

/// Reading a process's start record (arguments and environment), as the kernel gives it.
final class ProcArgsTests: XCTestCase {
    private func record(argc: Int32, _ strings: [String], padding: Int = 3) -> ArraySlice<UInt8> {
        var bytes = withUnsafeBytes(of: argc.littleEndian) { Array($0) }
        for (n, s) in strings.enumerated() {
            bytes += Array(s.utf8) + [0]
            if n == 0 { bytes += [UInt8](repeating: 0, count: padding) } // (after the executable's path)
        }
        return bytes[...]
    }

    func testArgumentsAndEnvironment() throws {
        let p = try XCTUnwrap(Profiles.parseProcArgs(record(argc: 2, ["/bin/claude", "claude", "--user-data-dir=/a b", "CLAUDE_CONFIG_DIR=/c=d", "X=1"])))
        XCTAssertEqual(p.args, ["claude", "--user-data-dir=/a b"])
        XCTAssertEqual(p.env, ["CLAUDE_CONFIG_DIR": "/c=d", "X": "1"])
    }

    func testAnEmptyArgumentKeepsItsPlace() throws {
        let p = try XCTUnwrap(Profiles.parseProcArgs(record(argc: 3, ["/bin/claude", "claude", "", "--x", "HOME=/h"])))
        XCTAssertEqual(p.args, ["claude", "", "--x"])
        XCTAssertEqual(p.env, ["HOME": "/h"])
    }

    func testBrokenRecords() {
        XCTAssertNil(Profiles.parseProcArgs([1, 0, 0][...]), "too short")
        XCTAssertNil(Profiles.parseProcArgs(record(argc: -1, ["/bin/x", "x"])), "a negative count")
        XCTAssertNil(Profiles.parseProcArgs(record(argc: 5, ["/bin/x", "x"])), "fewer arguments than counted")
        XCTAssertEqual(Profiles.parseProcArgs(record(argc: 0, ["/bin/x"]))?.args, [])
    }
}

/// Telling Claude Code from other processes, however it was installed.
final class ClaudeCodeProcessTests: XCTestCase {
    func testInstalls() {
        // Native install: a link named claude to a binary named after its version.
        XCTAssertTrue(Profiles.isClaudeCode(executable: "/Users/a/.local/share/claude/versions/2.1.351", arguments: ["claude"]))
        XCTAssertTrue(Profiles.isClaudeCode(executable: "/Users/a/.local/share/claude/versions/2.1.351", arguments: []))
        // The desktop app's own.
        XCTAssertTrue(Profiles.isClaudeCode(executable: "/x/claude-code-fixed/a/claude.app/Contents/MacOS/claude", arguments: []))
        // npm.
        XCTAssertTrue(Profiles.isClaudeCode(executable: "/opt/homebrew/bin/node",
                                            arguments: ["node", "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/cli.js"]))
        // Started through a link named claude.
        XCTAssertTrue(Profiles.isClaudeCode(executable: "/bin/sleep", arguments: ["/tmp/bin/claude", "600"]))
    }

    func testOthers() {
        XCTAssertFalse(Profiles.isClaudeCode(executable: "/bin/zsh", arguments: ["-zsh"]))
        XCTAssertFalse(Profiles.isClaudeCode(executable: "/opt/homebrew/bin/node", arguments: ["node", "server.js"]))
        XCTAssertFalse(Profiles.isClaudeCode(executable: "/Applications/Claude.app/Contents/MacOS/Claude", arguments: ["Claude"]))
        XCTAssertFalse(Profiles.isClaudeCode(executable: "/usr/bin/notclaude", arguments: ["notclaude"]))
    }

    /// A session file is believed by when its process started, whatever that process is called.
    func testSessionFileAndItsProcess() throws {
        let pid = NSNumber(value: getpid())
        let started = try XCTUnwrap(Profiles.startTime(of: getpid()))
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        let ms = { (d: Date) in NSNumber(value: d.timeIntervalSince1970 * 1000) }

        XCTAssertTrue(Profiles.runsSession(["pid": pid, "procStart": utc.string(from: started)]), "its own process")
        XCTAssertFalse(Profiles.runsSession(["pid": pid, "procStart": utc.string(from: started - 3600)]),
                       "a process number reused by a later process")
        XCTAssertTrue(Profiles.runsSession(["pid": pid, "startedAt": ms(started + 60)]), "started before its session")
        XCTAssertFalse(Profiles.runsSession(["pid": pid, "startedAt": ms(started - 3600)]),
                       "started after the session it is said to run")
        XCTAssertFalse(Profiles.runsSession(["pid": pid]), "no times: by name, and this test is not Claude Code")
        XCTAssertFalse(Profiles.runsSession(["pid": NSNumber(value: 0), "startedAt": ms(started + 60)]))
    }
}

/// ChatGPT and Codex follow the rule every source does: only what is open is listed.
final class ChatGPTListingTests: XCTestCase {
    private let now = Date()
    private var cutoff: Date { now.addingTimeInterval(-24 * 3600) }

    private func item(hoursAgo: Double, working: Bool = false) -> ChatGPTWatcher.Item {
        ChatGPTWatcher.Item(id: "chatgpt-x", title: "", thinking: working, lastActivity: now.addingTimeInterval(-hoursAgo * 3600),
                            url: "", source: "Codex")
    }

    func testWhileTheAppRunsItsLastDayIsListed() {
        XCTAssertTrue(ChatGPTWatcher.isListed(item(hoursAgo: 2), appOpen: true, cutoff: cutoff))
        XCTAssertFalse(ChatGPTWatcher.isListed(item(hoursAgo: 30), appOpen: true, cutoff: cutoff), "older than a day")
    }

    func testOnceTheAppQuitsOnlyWhatWorksIsListed() {
        XCTAssertFalse(ChatGPTWatcher.isListed(item(hoursAgo: 0.1), appOpen: false, cutoff: cutoff), "the app is closed")
        XCTAssertTrue(ChatGPTWatcher.isListed(item(hoursAgo: 30, working: true), appOpen: false, cutoff: cutoff),
                      "a Codex session working from the command line is open")
    }
}

/// The desktop app's Code sessions are listed while the app has them: one archived or deleted there leaves.
final class DesktopCodeListTests: XCTestCase {
    private func session(_ title: String, id: String = "desktop-code-local_1", key: String = "",
                         status: SessionStatus = .done) -> Session {
        var s = Session(id: id, title: title, cwd: "", appBundle: "", termProgram: "", status: status,
                        since: Date(), lastUpdate: Date())
        s.titleSource = .claude
        s.sourceOverride = "Claude app"
        s.desktopKey = key
        s.dataDir = "/copy"
        return s
    }

    private let appList = ["Vapi voice call parameters Merged", "Multi-account Claude Desktop workflow",
                           "11Labs agents feature flag Running"]

    func testOneTheAppNoLongerListsIsGone() {
        XCTAssertTrue(DesktopWatcher.goneFromApp(session("Multi-account Claude desktop launcher"), appList: appList, shownNow: false))
        // (A Claude Code session the app started: its row has the app's key.)
        XCTAssertTrue(DesktopWatcher.goneFromApp(session("Vapi connector to Claude window", id: "8c0bde80", key: "desktop-code-local_2"),
                                               appList: appList, shownNow: false))
    }

    func testOneTheAppListsStays() {
        XCTAssertFalse(DesktopWatcher.goneFromApp(session("Vapi voice call parameters"), appList: appList, shownNow: false),
                       "listed with its status words after the title")
        XCTAssertFalse(DesktopWatcher.goneFromApp(session("multi-account claude desktop workflow"), appList: appList, shownNow: false))
    }

    func testNothingIsJudgedWithoutTheAppsList() {
        let s = session("Multi-account Claude desktop launcher")
        XCTAssertFalse(DesktopWatcher.goneFromApp(s, appList: nil, shownNow: false), "no window showed the Code list")
        XCTAssertFalse(DesktopWatcher.goneFromApp(s, appList: [], shownNow: false))
        XCTAssertFalse(DesktopWatcher.goneFromApp(s, appList: appList, shownNow: true), "a window shows it")
        XCTAssertFalse(DesktopWatcher.goneFromApp(session("New one", status: .thinking), appList: appList, shownNow: false), "still working")
        var untitled = session("New session")
        untitled.titleSource = .placeholder
        XCTAssertFalse(DesktopWatcher.goneFromApp(untitled, appList: appList, shownNow: false), "not titled yet")
        XCTAssertFalse(DesktopWatcher.goneFromApp(session("A chat", id: "desktop-abc"), appList: appList, shownNow: false),
                       "a chat isn't in the Code list")
        XCTAssertFalse(DesktopWatcher.goneFromApp(session("Old cloud one", id: "desktop-code-session_1"), appList: appList, shownNow: false),
                       "a cloud session leaves by claude.ai's list")
    }

    func testTheListIsReadOnlyFromACodeWindowWhoseSidebarIsThere() {
        let code = "https://claude.ai/epitaxy/session_1"
        XCTAssertEqual(DesktopWatcher.codeList(url: code, title: "11Labs agents feature flag - Claude", links: appList), appList)
        XCTAssertNil(DesktopWatcher.codeList(url: code, title: "11Labs agents feature flag - Claude",
                                             links: ["Pull request #6155"]), "the sidebar is closed: only the conversation's links")
        XCTAssertNil(DesktopWatcher.codeList(url: "https://claude.ai/chat/1", title: "11Labs agents feature flag", links: appList),
                     "a chat's sidebar lists chats")
        XCTAssertNil(DesktopWatcher.codeList(url: "https://claude.ai/epitaxy", title: "Claude", links: appList), "no session open")
    }
}

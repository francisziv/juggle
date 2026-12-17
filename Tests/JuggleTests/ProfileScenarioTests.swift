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
        XCTAssertEqual(p.desktopFolders().filter { $0 == real(ws) }.count, 1)
        XCTAssertFalse(p.desktopFolders().contains(support + "/Claude-Second"))
        XCTAssertEqual(p.launchPath(ofDesktop: real(ws)), support + "/Claude-Second")
    }

    func testSameFolderOpenedTwice() throws {
        let x = try desktopFolder(support + "/Claude-x")
        let y = try desktopFolder(support + "/Claude-y")
        XCTAssertEqual(Profiles.sharedFolders([x, x]), [real(x)])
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
        let p = profiles()
        XCTAssertEqual(p.cliFolders(), [real(home + "/.claude")])
        p.saw([claude(configDir: cfg), claude(configDir: nil), claude(configDir: cfg, executable: "/usr/bin/notclaude")])
        XCTAssertEqual(Set(p.cliFolders()), [real(home + "/.claude"), real(cfg)])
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

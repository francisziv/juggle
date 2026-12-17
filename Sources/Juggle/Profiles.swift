import AppKit

/// The folders Claude keeps its profiles in, whatever they are called and wherever they are.
///
/// A desktop profile is a data folder of the Claude app (`--user-data-dir`, or the default folder when a
/// copy is started without one); a CLI profile is a Claude Code config folder (`CLAUDE_CONFIG_DIR`, or
/// `~/.claude`). Names mean nothing: a folder can be called anything, and two paths (a link and its
/// target) can reach the same folder. So a profile is known by its real path, links followed, and it is
/// found from what runs: the copies of the app, the `claude` processes and the hooks they send. Every
/// profile seen is remembered, so its sessions are still found after it stops running.
final class Profiles {
    static let shared = Profiles()

    enum Kind: String, Codable { case desktop, cli }

    private struct Entry: Codable {
        var kind: Kind
        /// The folder, links followed: what the profile is known by.
        var real: String
        /// The path it was last started with, as the user wrote it (a link name, say): used to start it again.
        var path: String
        var lastSeen: Date
    }

    /// A running process, as far as finding profiles goes (see `lookAtRunning`).
    struct RunningProcess {
        var executable: String
        var arguments: [String]
        var environment: [String: String]
        /// A copy of the Claude desktop app (else a `claude` process is looked for by its executable's name).
        var isDesktopApp = false
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:] // "<kind>|<real path>"
    private var saveWork: DispatchWorkItem?
    private let home: String
    private let file: URL

    /// A profile no copy or process has used for this long, and with no sessions in it since, is forgotten.
    private static let forgetAfter: TimeInterval = 30 * 24 * 3600

    /// `home` and `file` are the user's home folder and where the list is kept (others only in tests).
    init(home: String = Config.home, file: URL? = nil) {
        self.home = home
        self.file = file ?? Config.dataFolder.appendingPathComponent("profiles.json")
        load()
        // Whatever the list says, the two default folders are always looked at.
        saw(.desktop, desktopDefaultPath)
        saw(.cli, cliDefaultPath)
    }

    // MARK: - Paths

    /// Where the desktop app keeps its data when started without --user-data-dir, and Claude Code its
    /// config without CLAUDE_CONFIG_DIR.
    var desktopDefaultPath: String { (home as NSString).appendingPathComponent("Library/Application Support/Claude") }
    var cliDefaultPath: String { (home as NSString).appendingPathComponent(".claude") }
    /// The same, links followed, as they are now (a link can be pointed elsewhere at any time).
    var defaultDesktop: String { Self.real(desktopDefaultPath) }
    var defaultCLI: String { Self.real(cliDefaultPath) }

    static var defaultDesktopPath: String { shared.desktopDefaultPath }
    static var defaultCLIPath: String { shared.cliDefaultPath }

    /// The folder a path reaches, links followed.
    static func real(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static var defaultDesktop: String { shared.defaultDesktop }
    static var defaultCLI: String { shared.defaultCLI }

    /// Where a config folder's account is written: in it, and for the default folder in the home folder.
    func accountFiles(ofConfigDir dir: String) -> [String] {
        var files = [dir + "/.claude.json"]
        if Self.real(dir) == defaultCLI { files.append((home as NSString).appendingPathComponent(".claude.json")) }
        return files
    }

    // MARK: - What is known

    /// Every desktop data folder to look in, by real path.
    func desktopFolders() -> [String] { folders(.desktop) }

    /// Every Claude Code config folder to look in, by real path.
    func cliFolders() -> [String] { folders(.cli) }

    /// The path to start a desktop profile with: the one it was last started with.
    func launchPath(ofDesktop real: String) -> String {
        lock.lock(); defer { lock.unlock() }
        return entries["\(Kind.desktop.rawValue)|\(real)"]?.path ?? real
    }

    /// This folder is in use (a copy runs on it, a session came from it, its sessions are recent).
    /// Returns its real path.
    @discardableResult
    func saw(_ kind: Kind, _ path: String, now: Date = Date()) -> String {
        let real = Self.real(path)
        guard !real.isEmpty else { return real }
        let key = "\(kind.rawValue)|\(real)"
        lock.lock()
        let before = entries[key]
        var entry = before ?? Entry(kind: kind, real: real, path: path, lastSeen: now)
        entry.path = path
        // (Written down at most once an hour per folder: "seen" is a matter of days.)
        let changed = before == nil || before?.path != path || now.timeIntervalSince(before?.lastSeen ?? .distantPast) > 3600
        if changed { entry.lastSeen = now }
        entries[key] = entry
        lock.unlock()
        if changed { scheduleSave() }
        return real
    }

    /// Looks at what runs right now: each copy of the desktop app and each `claude` process.
    func lookAtRunning() {
        var running: [RunningProcess] = []
        let copies = Set(NSRunningApplication.runningApplications(withBundleIdentifier: DesktopWatcher.bundleID).map(\.processIdentifier))
        for pid in Self.allPIDs() {
            let isCopy = copies.contains(pid)
            guard let exe = Self.executable(of: pid), isCopy || (exe as NSString).lastPathComponent == "claude",
                  let process = Self.arguments(of: pid) else { continue }
            running.append(RunningProcess(executable: exe, arguments: process.args, environment: process.env, isDesktopApp: isCopy))
        }
        saw(running)
    }

    /// Learns the profiles these processes use: a desktop copy's data folder, a `claude`'s config folder.
    func saw(_ running: [RunningProcess]) {
        for p in running {
            if p.isDesktopApp {
                saw(.desktop, Self.dataFolder(arguments: p.arguments) ?? desktopDefaultPath)
            } else if (p.executable as NSString).lastPathComponent == "claude" {
                saw(.cli, p.environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? cliDefaultPath)
            }
        }
    }

    /// The data folder a desktop copy was started with (`--user-data-dir=`), as written; nil for the default.
    static func dataFolder(arguments: [String]) -> String? {
        let flag = "--user-data-dir="
        return arguments.first { $0.hasPrefix(flag) && $0.count > flag.count }.map { String($0.dropFirst(flag.count)) }
    }

    private func folders(_ kind: Kind) -> [String] {
        lock.lock()
        let list = entries.values.filter { $0.kind == kind }.map(\.real)
        lock.unlock()
        let defaults = kind == .desktop ? defaultDesktop : defaultCLI
        return Array(Set(list + [defaults])).sorted().filter { Self.isProfile($0, kind) || $0 == defaults }
    }

    /// The folders (real paths) that more than one running copy uses, from each copy's folder.
    static func sharedFolders(_ copies: [String]) -> [String] {
        Dictionary(grouping: copies.map(real), by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
    }

    /// Whether a folder holds a profile of this kind, from what is in it (never from its name).
    static func isProfile(_ folder: String, _ kind: Kind) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        func dir(_ name: String) -> Bool { fm.fileExists(atPath: folder + "/" + name, isDirectory: &isDir) && isDir.boolValue }
        switch kind {
        case .desktop: return dir("claude-code-sessions") || dir("local-agent-mode-sessions") || fm.fileExists(atPath: folder + "/config.json")
        case .cli: return dir("projects")
        }
    }

    // MARK: - Remembering

    private func load() {
        let now = Date()
        if let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode([Entry].self, from: data) {
            for e in list where now.timeIntervalSince(e.lastSeen) < Self.forgetAfter
                && FileManager.default.fileExists(atPath: e.real) {
                entries["\(e.kind.rawValue)|\(e.real)"] = e
            }
            return
        }
        // First launch: start from the folders laid out the usual way, so nothing listed so far goes missing.
        // From then on, only what runs adds to the list.
        let fm = FileManager.default
        let support = (home as NSString).appendingPathComponent("Library/Application Support")
        for name in (try? fm.contentsOfDirectory(atPath: support)) ?? [] where name == "Claude" || name.hasPrefix("Claude-") {
            let path = (support as NSString).appendingPathComponent(name)
            if Self.isProfile(Self.real(path), .desktop) { seed(.desktop, path, now) }
        }
        for name in (try? fm.contentsOfDirectory(atPath: home)) ?? [] where name == ".claude" || name.hasPrefix(".claude-") {
            let path = (home as NSString).appendingPathComponent(name)
            if Self.isProfile(Self.real(path), .cli) { seed(.cli, path, now) }
        }
        scheduleSave()
    }

    private func seed(_ kind: Kind, _ path: String, _ now: Date) {
        let real = Self.real(path)
        let key = "\(kind.rawValue)|\(real)"
        // A link and its folder are one profile; the folder's own name is kept as its path.
        if entries[key] == nil || path == real { entries[key] = Entry(kind: kind, real: real, path: path, lastSeen: now) }
    }

    private func scheduleSave() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.saveWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.save() }
            self.saveWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }
    }

    /// Writes the list now (it is otherwise written a moment after a change).
    func save() {
        lock.lock()
        let list = entries.values.sorted { ($0.kind.rawValue, $0.real) < ($1.kind.rawValue, $1.real) }
        lock.unlock()
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    // MARK: - Processes

    /// The data folder a copy of the desktop app was started on, as written (a link name, say).
    static func launchPath(ofPID pid: pid_t) -> String {
        arguments(of: pid).flatMap { dataFolder(arguments: $0.args) } ?? defaultDesktopPath
    }

    /// A process's arguments and environment (only readable for the user's own processes).
    static func arguments(of pid: pid_t) -> (args: [String], env: [String: String])? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return parseProcArgs(buffer.prefix(size))
    }

    /// Reads the kernel's record of a process's start (KERN_PROCARGS2): a 32-bit argument count, the
    /// executable's path, NUL padding, then that many arguments (empty ones included) and the environment,
    /// each ending in a NUL. Nil for a record that doesn't hold together.
    static func parseProcArgs(_ bytes: ArraySlice<UInt8>) -> (args: [String], env: [String: String])? {
        guard bytes.count > 4 else { return nil }
        let start = bytes.startIndex
        let argc = Int(Int32(littleEndian: bytes[start..<start + 4].withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }))
        guard argc >= 0 else { return nil }
        var i = start + 4
        // The executable's path, then the padding after it.
        while i < bytes.endIndex, bytes[i] != 0 { i += 1 }
        while i < bytes.endIndex, bytes[i] == 0 { i += 1 }
        func next() -> String? {
            guard i < bytes.endIndex, let end = bytes[i...].firstIndex(of: 0) else { return nil }
            defer { i = end + 1 }
            return String(decoding: bytes[i..<end], as: UTF8.self)
        }
        var args: [String] = []
        args.reserveCapacity(argc)
        for _ in 0..<argc {
            guard let arg = next() else { return nil }
            args.append(arg)
        }
        var env: [String: String] = [:]
        while let entry = next(), !entry.isEmpty {
            guard let eq = entry.firstIndex(of: "=") else { continue }
            env[String(entry[..<eq])] = String(entry[entry.index(after: eq)...])
        }
        return (args, env)
    }

    private static func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        return Array(pids.prefix(max(0, Int(n)))).filter { $0 > 0 }
    }

    private static func executable(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}

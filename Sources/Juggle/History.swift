import Foundation

/// Keeps the panel's list across restarts, and finds Claude desktop Code sessions that finished
/// before Juggle was running. Everything stays in files on this Mac.
enum History {
    struct Saved: Codable {
        var sessions: [Row] = []
        /// Rows removed by hand → when, so they don't come back until there is something new in them.
        var dismissed: [String: Date] = [:]
    }

    struct Row: Codable {
        let id, title, cwd, appBundle, termProgram, entrypoint, url, source, status: String
        let since, lastUpdate: Date
    }

    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Juggle/sessions.json")
    }

    static func load() -> Saved {
        guard let data = try? Data(contentsOf: file) else { return Saved() }
        return (try? JSONDecoder().decode(Saved.self, from: data)) ?? Saved()
    }

    static func save(_ saved: Saved) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Code sessions of the Claude desktop app with activity since `cutoff` (it keeps one small JSON file for each).
    static func recentClaudeSessions(since cutoff: Date) -> [Session] {
        struct Entry: Decodable {
            let cliSessionId: String?
            let title: String?
            let cwd: String?
            let lastActivityAt: Double?
            let isArchived: Bool?
        }
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var found: [Session] = []
        for case let f as URL in files where f.lastPathComponent.hasPrefix("local_") && f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f), let e = try? JSONDecoder().decode(Entry.self, from: data),
                  let id = e.cliSessionId, !id.isEmpty, e.isArchived != true, let ms = e.lastActivityAt else { continue }
            let when = Date(timeIntervalSince1970: ms / 1000)
            guard when > cutoff else { continue }
            let title = e.title ?? ""
            found.append(Session(id: id, title: title.isEmpty ? "Claude session" : title, cwd: e.cwd ?? "",
                                 appBundle: DesktopWatcher.bundleID, termProgram: "", entrypoint: "claude-desktop",
                                 status: .done, since: when, lastUpdate: when))
        }
        return found
    }
}

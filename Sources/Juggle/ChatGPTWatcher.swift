import AppKit
import Foundation
import SQLite3

/// Follows ChatGPT (the desktop app, and Codex sessions on this Mac) by reading the app's own local records:
/// - ~/.codex/sqlite/codex.db: the list of chats (title, last activity)
/// - the app's log: which of them are being answered right now (see ChatGPTLog)
/// - ~/.codex/sessions: one file per local Codex session, with "task started" / "task complete" lines
/// Strictly read-only, and it needs no permission. These are internal files of the app, so an update to
/// ChatGPT can change them; then ChatGPT rows just stop appearing.
/// It can tell "thinking" from "done", but not when ChatGPT is waiting for an approval.
/// Like a copy of the Claude app, the ChatGPT app counts as open on everything of the last 24 hours while it
/// runs (see `isListed`). They are read again the moment one of those files changes or the app starts or quits.
final class ChatGPTWatcher {
    static let bundleID = "com.openai.codex"
    static let idPrefix = "chatgpt-"

    struct Item {
        let id: String
        let title: String
        let thinking: Bool
        let lastActivity: Date
        let url: String
        let source: String
    }

    private let queue = DispatchQueue(label: "Juggle.ChatGPTWatcher", qos: .utility)
    private let codexHome = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    private let maxAge: TimeInterval
    private let onUpdate: ([Item]) -> Void
    private let folders = FolderWatch()
    private var backstop: Timer?
    private var busy = false
    private var again = false
    private let log = ChatGPTLog()

    init(maxAge: TimeInterval, onUpdate: @escaping ([Item]) -> Void) {
        self.maxAge = maxAge
        self.onUpdate = onUpdate
    }

    func start() {
        folders.onChange = { [weak self] _ in self?.poll() }
        folders.watch(watched)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.bundleID else { return }
                // (An app that quits is still listed as running for a moment.)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.poll() }
            }
        }
        // For what no file says: a turn that went quiet ended, and a chat ages past 24 hours.
        backstop = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    /// The chat list, the Codex session files and the app's log (each of those folders may not exist yet).
    private var watched: [String] {
        [codexHome.appendingPathComponent("sqlite").path, codexHome.appendingPathComponent("sessions").path,
         ChatGPTLog.root.path]
    }

    /// Reads now, or once the read under way is over; at most once a second, as the app's log changes often.
    private func poll() {
        folders.watch(watched) // (a folder made since the last look)
        guard !busy else { again = true; return }
        busy = true
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first?.processIdentifier
        queue.async { [weak self] in
            let items = self?.read(pid: pid)
            DispatchQueue.main.async {
                guard let self else { return }
                // nil = the database was busy or unreadable this time: keep what is shown.
                if let items { self.onUpdate(items) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.busy = false
                    if self.again { self.again = false; self.poll() }
                }
            }
        }
    }

    /// Only what is open is listed: everything of the last 24 hours while the app runs, and a session that is
    /// working whether it does or not (the `codex` command runs it).
    static func isListed(_ item: Item, appOpen: Bool, cutoff: Date) -> Bool {
        item.thinking || appOpen && item.lastActivity > cutoff
    }

    // MARK: - Reading

    private struct Chat { var title = ""; var date = Date.distantPast }

    private func read(pid: pid_t?) -> [Item]? {
        let cutoff = Date().addingTimeInterval(-maxAge)
        let dbPath = codexHome.appendingPathComponent("sqlite/codex.db").path
        var chats: [String: Chat] = [:]
        var local: [String: Chat] = [:]
        let active = pid.map { log.runningChats(pid: $0) } ?? []

        if FileManager.default.fileExists(atPath: dbPath) {
            var db: OpaquePointer?
            defer { sqlite3_close(db) }
            guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
            sqlite3_busy_timeout(db, 300)

            let ok = query(db, """
                SELECT thread_id, display_title, source_recency_at, source_kind
                FROM local_thread_catalog WHERE missing_candidate = 0
                """) { row in
                let id = text(row, 0)
                if text(row, 3) == "chatgpt" {
                    chats[id] = Chat(title: text(row, 1), date: date(sqlite3_column_double(row, 2)))
                } else {
                    local[id] = Chat(title: text(row, 1), date: date(sqlite3_column_double(row, 2)))
                }
            }
            guard ok else { return nil }
        }

        var items: [Item] = []
        for (id, chat) in chats where chat.date > cutoff || active.contains(id) {
            items.append(Item(id: Self.idPrefix + id, title: chat.title, thinking: active.contains(id),
                              lastActivity: chat.date, url: "https://chatgpt.com/c/\(id)", source: "ChatGPT"))
        }
        for id in active where chats[id] == nil { // a new chat that isn't in the list yet
            items.append(Item(id: Self.idPrefix + id, title: "", thinking: true,
                              lastActivity: Date(), url: "https://chatgpt.com/c/\(id)", source: "ChatGPT"))
        }
        return (items + localSessions(since: cutoff, known: local)).filter { Self.isListed($0, appOpen: pid != nil, cutoff: cutoff) }
    }

    /// Codex sessions that run on this Mac, from the app or from the `codex` command.
    private func localSessions(since cutoff: Date, known: [String: Chat]) -> [Item] {
        let root = codexHome.appendingPathComponent("sessions")
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        var items: [Item] = []
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified > cutoff else { continue }
            let name = file.deletingPathExtension().lastPathComponent // rollout-<date>-<uuid>
            guard name.count > 36, let last = lastTurn(in: file) else { continue }
            let id = String(name.suffix(36))
            // A turn with no end and no writing for an hour was interrupted.
            let thinking = last.running && Date().timeIntervalSince(modified) < 3600
            // Opening an old session touches its file, so go by the last turn, not by the file's date.
            // Sessions imported from another app are written today but are old: the app's list knows their real date.
            let activity = min(last.date, known[id]?.date ?? last.date)
            guard thinking || activity > cutoff else { continue }
            items.append(Item(id: Self.idPrefix + id, title: known[id]?.title ?? "Codex session", thinking: thinking,
                              lastActivity: activity, url: "codex://threads/\(id)", source: "Codex"))
        }
        return items
    }

    /// The last "task started / complete / aborted" line, looking at the end of the file first.
    private func lastTurn(in file: URL) -> (running: Bool, date: Date)? {
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        for window in [UInt64(256 << 10), UInt64(8 << 20)] {
            try? handle.seek(toOffset: size > window ? size - window : 0)
            guard let data = try? handle.readToEnd() else { return nil }
            for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
                // Cheap check first: most lines are long messages we don't need to parse.
                guard line.range(of: Data(#""event_msg""#.utf8)) != nil,
                      let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      json["type"] as? String == "event_msg",
                      let type = (json["payload"] as? [String: Any])?["type"] as? String,
                      ["task_started", "task_complete", "turn_aborted"].contains(type),
                      let stamp = json["timestamp"] as? String, let when = Self.iso.date(from: stamp) else { continue }
                return (type == "task_started", when)
            }
            if size <= window { break }
        }
        return nil
    }

    // MARK: - Helpers

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private func date(_ v: Double) -> Date { Date(timeIntervalSince1970: v > 1e11 ? v / 1000 : v) }

    private func text(_ row: OpaquePointer?, _ i: Int32) -> String {
        sqlite3_column_text(row, i).map { String(cString: $0) } ?? ""
    }

    private func query(_ db: OpaquePointer?, _ sql: String, _ each: (OpaquePointer?) -> Void) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: each(stmt)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }
}

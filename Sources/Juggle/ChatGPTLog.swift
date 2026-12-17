import Foundation

/// Tells which ChatGPT chats are being answered right now, from the log the ChatGPT app keeps on this Mac.
/// Each answer of an agent ("Work") chat is logged as "prepared … route" when it starts, and as "canceled … route"
/// or a refetch with statusBefore=idle when it ends. Only ids, times and these words are used; nothing is stored.
/// Plain chats are not logged this way, so for them only "done" is known.
final class ChatGPTLog {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/com.openai.codex")
    private var root: URL { Self.root }
    private var pid: pid_t = 0
    private var offsets: [URL: UInt64] = [:]
    private var running: [String: Date] = [:]
    /// A new chat has temporary ids until the server names it: temporary id → the next one, up to the real id.
    private var aliases: [String: String] = [:]

    /// Ids of the chats being answered by the app with this process id.
    func runningChats(pid: pid_t) -> Set<String> {
        if pid != self.pid { // the app was restarted: what ran before it is over
            self.pid = pid
            offsets = [:]
            running = [:]
            aliases = [:]
        }
        for file in files() { readNew(file) }
        let oldest = Date().addingTimeInterval(-6 * 3600) // in case an end was never logged
        running = running.filter { $0.value > oldest }
        return Set(running.keys.map(resolve).filter { !isTemporary($0) })
    }

    /// <root>/<yyyy>/<MM>/<dd>/codex-desktop-<uuid>-<pid>-t0-….log, with UTC dates.
    private func files() -> [URL] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy/MM/dd"
        return [-86400.0, 0].flatMap { offset -> [URL] in
            let dir = root.appendingPathComponent(f.string(from: Date().addingTimeInterval(offset)))
            let all = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            return all.filter { $0.lastPathComponent.contains("-\(pid)-t0-") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
    }

    private func readNew(_ file: URL) {
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? handle.seekToEnd() else { return }
        defer { try? handle.close() }
        let start = offsets[file] ?? 0
        guard size > start, (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd(),
              let end = data.lastIndex(of: UInt8(ascii: "\n")) else { return } // only whole lines
        offsets[file] = start + UInt64(end - data.startIndex + 1)
        for line in data[...end].split(separator: UInt8(ascii: "\n")) {
            guard line.range(of: Self.marks[0]) != nil || line.range(of: Self.marks[1]) != nil else { continue }
            self.handle(String(decoding: line, as: UTF8.self))
        }
    }

    private static let marks = [Data("IAB_LIFECYCLE".utf8), Data("chatgpt_conversation_refetch_started".utf8)]

    private func handle(_ line: String) {
        if line.contains("prepared local Work session route") {
            if let id = field("conversationId", line) { running[id] = time(line) }
        } else if line.contains("canceled local Work session route") {
            if let id = field("conversationId", line) { finish(id) }
        } else if line.contains("chatgpt_conversation_refetch_started") {
            guard let id = field("conversationId", line) else { return }
            switch field("statusBefore", line) {
            case "idle": finish(id)
            case "active-tpp-turn": if !running.keys.contains(where: { resolve($0) == id }) { running[id] = time(line) }
            default: break
            }
        } else if line.contains("reassigned browser use route") {
            guard let a = field("sourceConversationId", line), let b = field("targetConversationId", line) else { return }
            // Of two temporary ids, "client-new-thread" is the one that gets linked to the real id.
            if isTemporary(a), !a.hasPrefix("client-new-thread") {
                link(a, to: b)
            } else if isTemporary(b) {
                link(b, to: a)
            } else if isTemporary(a) {
                link(a, to: b)
            }
        } else if line.contains("browser sidebar owner sync") {
            guard let id = field("conversationId", line), isTemporary(id),
                  let path = field("ownerRoutePath", line), path.hasPrefix("/c/") else { return }
            let real = String(path.dropFirst(3).prefix { $0 != "?" && $0 != "/" })
            if !isTemporary(real), !real.isEmpty { link(id, to: real) }
        }
    }

    private func finish(_ id: String) {
        let real = resolve(id)
        running = running.filter { resolve($0.key) != real }
    }

    private func link(_ id: String, to next: String) {
        if resolve(next) != id { aliases[id] = next } // never a loop
    }

    private func resolve(_ id: String) -> String {
        var id = id
        for _ in 0..<8 { guard let next = aliases[id] else { break }; id = next }
        return id
    }

    private func isTemporary(_ id: String) -> Bool { id.hasPrefix("client-new-thread") || id.hasPrefix("local-chatgpt") }

    private func time(_ line: String) -> Date {
        ChatGPTWatcher.iso.date(from: String(line.prefix { $0 != " " })) ?? Date()
    }

    private func field(_ name: String, _ line: String) -> String? {
        guard let r = line.range(of: " \(name)=") else { return nil }
        let v = line[r.upperBound...].prefix { $0 != " " }
        return v.isEmpty ? nil : String(v)
    }
}

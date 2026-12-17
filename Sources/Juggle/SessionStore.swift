import AppKit
import Foundation

enum SessionStatus: String {
    case thinking, waiting, done

    var label: String {
        switch self {
        case .thinking: return "Thinking"
        case .waiting: return "Needs you"
        case .done: return "Done"
        }
    }

    /// Sort order: what needs you first, then what's running, then finished.
    var rank: Int {
        switch self {
        case .waiting: return 0
        case .thinking: return 1
        case .done: return 2
        }
    }
}

struct Session: Identifiable, Equatable {
    let id: String
    var title: String
    var cwd: String
    var appBundle: String
    var termProgram: String
    /// How Claude Code was started, e.g. "claude-vscode" for the Cursor/VS Code chat panel, "cli" for a terminal.
    var entrypoint: String = ""
    /// Set for sessions reported by the Chrome extension: the chat's URL and where it runs.
    var url: String = ""
    var sourceOverride: String = ""
    var note: String? // shown instead of the status and time
    var status: SessionStatus
    var since: Date
    var lastUpdate: Date
    /// First message plus the latest few, used to write the AI title.
    var prompts: [String] = []
    var turns: Int = 0

    var project: String { (cwd as NSString).lastPathComponent }

    /// Where the session runs, from the app that launched the hook.
    var sourceLabel: String {
        if !sourceOverride.isEmpty { return sourceOverride }
        let b = appBundle.lowercased()
        if b.contains("todesktop") || b.contains("cursor") { return "Cursor" }
        if b.contains("vscode") { return "VS Code" }
        if b.contains("iterm") { return "iTerm" }
        if b.contains("warp") { return "Warp" }
        if b.contains("ghostty") { return "Ghostty" }
        if b.contains("com.apple.terminal") { return "Terminal" }
        if b.contains("anthropic") { return "Claude app" }
        if termProgram == "vscode" { return "Cursor" }
        return "Claude Code"
    }

    var isEditor: Bool { ["Cursor", "VS Code"].contains(sourceLabel) }

    /// A session in the editor's Claude chat panel (not the CLI in its terminal): it has a tab we can open by id.
    var isEditorTab: Bool {
        guard isEditor else { return false }
        if entrypoint.lowercased().contains("vscode") { return true }
        return entrypoint.isEmpty && termProgram.isEmpty
    }

    /// URL scheme the editor registers: cursor:// or vscode://
    var editorScheme: String { sourceLabel == "VS Code" ? "vscode" : "cursor" }

    func elapsed(at now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(since)))
        let text: String
        if s < 60 { text = "now" }
        else if s < 3600 { text = "\(s / 60) min" }
        else { text = "\(s / 3600) h" }
        return status == .done && text != "now" ? text + " ago" : text
    }
}

/// The JSON Claude Code sends to every hook on stdin (only the fields we use).
struct HookPayload: Decodable {
    let sessionId: String
    let hookEventName: String?
    let cwd: String?
    let prompt: String?
    let message: String?
    // Sent by the Chrome extension (event "ExternalStatus").
    let status: String?
    let title: String?
    let url: String?
    let source: String?
}

final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [Session] = [] {
        didSet {
            onChange?()
            scheduleSave()
        }
    }
    var onChange: (() -> Void)?

    private var cleanupTimer: Timer?
    private let titler = Titler()
    private var desktopWatcher: DesktopWatcher?
    private var chatGPTWatcher: ChatGPTWatcher?
    private var doneWatcher: DoneWatcher?
    private var dismissed: [String: Date] = [:]
    private var saveWork: DispatchWorkItem?

    /// How long a finished session stays in the list.
    private static let keepDone: TimeInterval = 24 * 3600

    /// True while desktop watching is on but Accessibility isn't allowed yet (the panel shows an "Allow" row).
    @Published private(set) var desktopNeedsPermission = false {
        didSet { onChange?() }
    }

    /// Experimental: follow regular chats in the Claude desktop app (needs Accessibility permission).
    @Published var watchDesktop: Bool = UserDefaults.standard.bool(forKey: "watchDesktop") {
        didSet {
            UserDefaults.standard.set(watchDesktop, forKey: "watchDesktop")
            desktopWatcher?.setEnabled(watchDesktop)
            doneWatcher?.setEnabled(watchDesktop)
        }
    }

    init() {
        restore()
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.removeStale()
        }
        desktopWatcher = DesktopWatcher(store: self)
        desktopWatcher?.onPermissionChange = { [weak self] needs in
            if self?.desktopNeedsPermission != needs { self?.desktopNeedsPermission = needs }
        }
        if watchDesktop { desktopWatcher?.setEnabled(true) }
        doneWatcher = DoneWatcher { [weak self] in self?.applyDone($0) }
        doneWatcher?.setEnabled(watchDesktop)
        chatGPTWatcher = ChatGPTWatcher(maxAge: Self.keepDone) { [weak self] in self?.applyChatGPT($0) }
        chatGPTWatcher?.start()
    }

    // MARK: - Keeping the list across restarts

    private func restore() {
        let saved = History.load()
        dismissed = saved.dismissed
        var list = saved.sessions.map { r -> Session in
            // Something that ran a moment ago most likely still does (Juggle was only restarted): don't call it done.
            let fresh = Date().timeIntervalSince(r.lastUpdate) < 1800
            let status = SessionStatus(rawValue: r.status) ?? .done
            return Session(id: r.id, title: r.title, cwd: r.cwd, appBundle: r.appBundle, termProgram: r.termProgram,
                    entrypoint: r.entrypoint, url: r.url, sourceOverride: r.source,
                    status: status == .thinking && !fresh ? .done : status, since: r.since, lastUpdate: r.lastUpdate)
        }
        let known = Set(list.map(\.id))
        list += History.recentClaudeSessions(since: Date().addingTimeInterval(-Self.keepDone))
            .filter { !known.contains($0.id) && !isDismissed($0.id, at: $0.since) }
        sessions = list
        removeStale()
        sortSessions()
    }

    /// Writes the list at most once every 2 seconds. Rows that their own watcher finds again are left out.
    private func scheduleSave() {
        guard saveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.saveWork = nil
            let oldest = Date().addingTimeInterval(-24 * 3600)
            self.dismissed = self.dismissed.filter { $0.value > oldest }
            let rows = self.sessions
                .filter { s in !["chrome-", "desktop-", ChatGPTWatcher.idPrefix, DoneWatcher.idPrefix].contains { s.id.hasPrefix($0) } }
                .map { History.Row(id: $0.id, title: $0.title, cwd: $0.cwd, appBundle: $0.appBundle,
                                   termProgram: $0.termProgram, entrypoint: $0.entrypoint, url: $0.url,
                                   source: $0.sourceOverride, status: $0.status.rawValue,
                                   since: $0.since, lastUpdate: $0.lastUpdate) }
            History.save(.init(sessions: rows, dismissed: self.dismissed))
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func isDismissed(_ id: String, at activity: Date) -> Bool {
        dismissed[id].map { $0 >= activity } ?? false
    }

    // MARK: - ChatGPT

    private func applyChatGPT(_ items: [ChatGPTWatcher.Item]) {
        let now = Date()
        var list = sessions
        let ids = Set(items.map(\.id))
        list.removeAll { $0.id.hasPrefix(ChatGPTWatcher.idPrefix) && !ids.contains($0.id) }

        for item in items {
            let chatID = String(item.id.dropFirst(ChatGPTWatcher.idPrefix.count))
            // Open in Chrome too: that row is live and knows its tab, so keep only that one.
            if list.contains(where: { $0.id.hasPrefix("chrome-") && $0.url.hasSuffix("/" + chatID) }) {
                list.removeAll { $0.id == item.id }
                continue
            }
            let status: SessionStatus = item.thinking ? .thinking : .done
            let title = item.title.isEmpty ? "ChatGPT chat" : item.title
            if let i = list.firstIndex(where: { $0.id == item.id }) {
                var s = list[i]
                s.title = title
                if s.status != status {
                    s.status = status
                    s.since = now
                    s.lastUpdate = now
                } else if !item.thinking, item.lastActivity > s.since {
                    s.since = item.lastActivity
                    s.lastUpdate = item.lastActivity
                }
                list[i] = s
            } else if item.thinking || !isDismissed(item.id, at: item.lastActivity) {
                let since = item.thinking ? now : item.lastActivity
                list.append(Session(id: item.id, title: title, cwd: "", appBundle: ChatGPTWatcher.bundleID,
                                    termProgram: "", url: item.url, sourceOverride: item.source,
                                    status: status, since: since, lastUpdate: since))
            }
        }
        list.sort(by: Self.inOrder)
        if list != sessions { sessions = list } // no change → no redraw
    }

    // MARK: - Done

    private func applyDone(_ items: [DoneWatcher.Item]) {
        let now = Date()
        var list = sessions
        let ids = Set(items.map(\.id))
        list.removeAll { $0.id.hasPrefix(DoneWatcher.idPrefix) && !ids.contains($0.id) }
        for item in items {
            if let i = list.firstIndex(where: { $0.id == item.id }) {
                guard list[i].status != item.status else { continue }
                list[i].status = item.status
                list[i].since = now
                list[i].lastUpdate = now
                list[i].note = nil
            } else if item.status != .done || dismissed[item.id] == nil {
                // Not working when first seen: nobody knows since when, so it is "Idle", below the rest.
                let idle = item.status == .done
                list.append(Session(id: item.id, title: item.title, cwd: "", appBundle: DoneWatcher.bundleID,
                                    termProgram: "", url: "", sourceOverride: "Done", note: idle ? "Idle" : nil,
                                    status: item.status, since: idle ? .distantPast : now, lastUpdate: now))
            }
        }
        list.sort(by: Self.inOrder)
        if list != sessions { sessions = list }
    }

    var firstWaiting: Session? { sessions.first { $0.status == .waiting } }
    var waitingCount: Int { sessions.filter { $0.status == .waiting }.count }

    // MARK: - Events from the hook

    func handle(body: Data, headers: [String: String]) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let p = try? decoder.decode(HookPayload.self, from: body) else {
            NSLog("Juggle: could not read hook payload")
            return
        }
        let event = p.hookEventName ?? headers["x-hook-event"] ?? ""
        let now = Date()

        switch event {
        case "UserPromptSubmit":
            upsert(p, headers: headers, now: now) { s in
                if s.title.isEmpty, let prompt = p.prompt { s.title = Self.titleFrom(prompt) }
                s.status = .thinking
                if let prompt = p.prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    s.prompts.append(prompt)
                    if s.prompts.count > 6 { s.prompts.remove(at: 1) } // keep the first + the latest 5
                    s.turns += 1
                }
            }
            retitleIfNeeded(p.sessionId)
        case "PreToolUse", "PostToolUse":
            update(p.sessionId, now: now) { s in s.status = .thinking }
        case "Notification":
            let msg = (p.message ?? "").lowercased()
            // "Claude is waiting for your input" fires ~60s after a finished turn:
            // that's not a real question, so a finished session stays "Done".
            if msg.contains("waiting for your input"),
               sessions.first(where: { $0.id == p.sessionId })?.status == .done { return }
            upsert(p, headers: headers, now: now) { s in s.status = .waiting }
        case "Stop":
            update(p.sessionId, now: now) { s in s.status = .done }
        case "SessionEnd":
            // The Claude desktop app closes idle sessions' processes; you can still open those, so they stay as "Done".
            if sessions.first(where: { $0.id == p.sessionId })?.entrypoint == "claude-desktop" {
                update(p.sessionId, now: now) { s in s.status = .done }
            } else {
                sessions.removeAll { $0.id == p.sessionId }
            }
        case "ExternalStatus":
            // A claude.ai tab in Chrome: the extension sends its status, title and URL directly.
            let status: SessionStatus
            switch p.status {
            case "thinking": status = .thinking
            case "waiting": status = .waiting
            default: status = .done
            }
            upsert(p, headers: headers, now: now) { s in
                s.status = status
                if let t = p.title, !t.isEmpty { s.title = t }
                if let u = p.url, u.hasPrefix("https://claude.ai/") || u.hasPrefix("https://chatgpt.com/") { s.url = u }
                s.sourceOverride = "Chrome"
            }
        default:
            break
        }
    }

    private func upsert(_ p: HookPayload, headers: [String: String], now: Date, _ change: (inout Session) -> Void) {
        if let i = sessions.firstIndex(where: { $0.id == p.sessionId }) {
            var s = sessions[i]
            let before = s.status
            if let e = headers["x-entrypoint"], !e.isEmpty { s.entrypoint = e }
            change(&s)
            if s.status != before { s.since = now }
            s.lastUpdate = now
            sessions[i] = s
        } else {
            var s = Session(
                id: p.sessionId,
                title: "",
                cwd: p.cwd ?? "",
                appBundle: headers["x-app-bundle"] ?? "",
                termProgram: headers["x-term-program"] ?? "",
                entrypoint: headers["x-entrypoint"] ?? "",
                status: .thinking,
                since: now,
                lastUpdate: now
            )
            change(&s)
            if s.title.isEmpty { s.title = s.project.isEmpty ? "Claude session" : s.project }
            sessions.append(s)
        }
        sortSessions()
    }

    private func update(_ id: String, now: Date, _ change: (inout Session) -> Void) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        var s = sessions[i]
        let before = s.status
        change(&s)
        if s.status != before { s.since = now }
        s.lastUpdate = now
        sessions[i] = s
        sortSessions()
    }

    private func sortSessions() {
        sessions.sort(by: Self.inOrder)
    }

    private static func inOrder(_ a: Session, _ b: Session) -> Bool {
        a.status.rank != b.status.rank ? a.status.rank < b.status.rank : a.since > b.since
    }

    /// Ask Claude for an overall title after the 1st message, then refresh it every 4 messages
    /// as the session's focus becomes clearer.
    private func retitleIfNeeded(_ id: String) {
        guard let s = sessions.first(where: { $0.id == id }),
              s.turns == 1 || (s.turns > 0 && s.turns % 4 == 0) else { return }
        titler.requestTitle(sessionID: id, project: s.project, prompts: s.prompts) { [weak self] title in
            guard let self, let i = self.sessions.firstIndex(where: { $0.id == id }) else { return }
            self.sessions[i].title = title
        }
    }

    /// First line of the first prompt, trimmed to a short title (shown until the AI title arrives).
    static func titleFrom(_ prompt: String) -> String {
        let line = prompt
            .split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.count > 46 ? String(clean.prefix(45)) + "…" : clean
    }

    // MARK: - Actions

    func clearDone() {
        let finished = sessions.filter { $0.status == .done && !$0.id.hasPrefix(DoneWatcher.idPrefix) } // Done's agents stay
        for s in finished { dismissed[s.id] = Date() }
        sessions.removeAll { s in finished.contains { $0.id == s.id } }
    }

    func remove(_ id: String) {
        dismissed[id] = Date()
        sessions.removeAll { $0.id == id }
    }

    func requestDesktopPermission() { desktopWatcher?.requestPermission() }

    func saveDesktopDebugSnapshot() { desktopWatcher?.saveDebugSnapshot() }

    func removeAll(where shouldRemove: (Session) -> Bool) { sessions.removeAll(where: shouldRemove) }

    /// Status from a watcher inside this app (the Claude desktop app watcher).
    func applyExternal(id: String, status: SessionStatus, title: String, url: String, source: String) {
        // A local Code session in the desktop app also reports through hooks; if that id is already listed,
        // keep the hook's version and don't add a second row for the same session.
        let prefix = "desktop-code-"
        if id.hasPrefix(prefix) {
            let raw = String(id.dropFirst(prefix.count))
            if sessions.contains(where: { $0.id == raw || raw.hasSuffix($0.id) }) { return }
        }
        let p = HookPayload(sessionId: id, hookEventName: "ExternalStatus", cwd: nil, prompt: nil, message: nil,
                            status: nil, title: title, url: url, source: source)
        upsert(p, headers: [:], now: Date()) { s in
            s.status = status
            if !title.isEmpty { s.title = title }
            s.url = url
            s.sourceOverride = source
        }
    }

    private func removeStale() {
        let now = Date()
        sessions.removeAll { s in
            if s.id.hasPrefix(DoneWatcher.idPrefix) { return false } // listed for as long as Done lists them
            let age = now.timeIntervalSince(s.lastUpdate)
            return age > Self.keepDone
        }
    }

    /// Bring the session's window to the front.
    func jump(to s: Session) {
        if s.id.hasPrefix(ChatGPTWatcher.idPrefix) {
            openChatGPT(s.url)
            return
        }
        if s.id.hasPrefix(DoneWatcher.idPrefix) {
            doneWatcher?.focus(sessionID: s.id)
            return
        }
        if s.url.hasPrefix("claude://") {
            // In the Claude desktop app: bring forward the window showing it (right copy of the app, right
            // account); if that window moved on and there's a single copy, its link reopens it.
            if desktopWatcher?.focus(sessionID: s.id) == true { return }
            run("/usr/bin/open", [s.url])
            return
        }
        if s.sourceLabel == "Chrome" {
            if !s.url.isEmpty, focusChromeTab(url: s.url) { return }
            run("/usr/bin/open", ["-b", "com.google.Chrome"])
            return
        }
        if s.isEditor, !s.cwd.isEmpty {
            // Opening the project folder focuses the existing Cursor window for it.
            if !s.appBundle.isEmpty {
                run("/usr/bin/open", ["-b", s.appBundle, s.cwd])
            } else {
                run("/usr/bin/open", ["-a", "Cursor", s.cwd])
            }
            // Then switch to the session's own Claude tab in that window.
            if s.isEditorTab,
               let id = s.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                let url = "\(s.editorScheme)://anthropic.claude-code/open?session=\(id)"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    self?.run("/usr/bin/open", [url])
                }
            }
            return
        }
        if !s.appBundle.isEmpty,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: s.appBundle).first {
            app.activate(options: [.activateAllWindows])
        }
    }

    /// Opens a chat in the ChatGPT app. Its chatgpt.com links go to the right chat but leave the window where it is,
    /// so codex://launch, which only brings the window forward, goes first.
    private func openChatGPT(_ url: String) {
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: ChatGPTWatcher.bundleID).first
        // By path: another copy (an installer disk image, for example) can have the same bundle id.
        let target = app?.bundleURL.map { ["-a", $0.path] } ?? ["-b", ChatGPTWatcher.bundleID]
        guard url.hasPrefix("https://") else { // a local Codex session: its own link does both
            run("/usr/bin/open", target + [url])
            return
        }
        run("/usr/bin/open", target + ["codex://launch"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.run("/usr/bin/open", target + [url])
        }
    }

    /// Finds the Chrome tab showing this chat and brings it (and its window) to the front.
    /// The first time, macOS asks to let Juggle control Google Chrome.
    private func focusChromeTab(url: String) -> Bool {
        let safe = url.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Google Chrome"
            repeat with w in windows
                set i to 0
                repeat with t in tabs of w
                    set i to i + 1
                    if (URL of t) starts with "\(safe)" then
                        set active tab index of w to i
                        set index of w to 1
                        activate
                        return "ok"
                    end if
                end repeat
            end repeat
        end tell
        return "missing"
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error { NSLog("Juggle: Chrome tab lookup failed: \(error)") }
        return result?.stringValue == "ok"
    }

    private func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
    }
}

import AppKit
import ScriptingBridge
import Foundation

enum SessionStatus: String, Codable {
    case thinking, waiting, done

    var label: String {
        switch self {
        case .thinking: return "Working"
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

/// Where a session lives. The list is grouped by this plus the account.
enum SessionKind: Int {
    case code, desktop, web

    var label: String {
        switch self {
        case .code: return "CLI"
        case .desktop: return "Desktop app"
        case .web: return "Web"
        }
    }
}

/// How good the title we hold is. A better source replaces a worse one, never the other way round.
enum TitleSource: Int, Codable {
    case placeholder, prompt, claude
}

struct Session: Identifiable, Equatable, Codable {
    let id: String
    var title: String
    var titleSource: TitleSource = .placeholder
    var cwd: String
    var appBundle: String
    var termProgram: String
    /// How Claude Code was started, e.g. "claude-vscode" for the Cursor/VS Code chat panel, "cli" for a terminal.
    var entrypoint: String = ""
    /// For chats: the address that opens it again (https://claude.ai/chat/… or claude://…).
    var url: String = ""
    /// "Chrome" or "Claude app" for sessions that don't come from Claude Code hooks.
    var sourceOverride: String = ""
    var status: SessionStatus
    var since: Date
    var lastUpdate: Date
    /// The account the session belongs to (an email address when known).
    var account: String = ""
    /// Claude Code config folder that holds the session's transcript (there can be one per account).
    var configDir: String = ""
    /// Data folder of the Claude desktop app copy the session belongs to (one per account).
    var dataDir: String = ""
    /// The id under which the desktop watcher saw this session in a window, when it differs from `id`.
    var desktopKey: String = ""
    /// It finished or asked for the user, and the user hasn't gone to it since.
    var unseen: Bool = false
    /// Marked as changed-and-not-looked-at. A session that needs you already says so more loudly.
    var marked: Bool { unseen && status != .waiting }
    /// Claude Code hooks report this session's status (so nothing else should guess it).
    var hooked: Bool = false
    /// Set when the user pinned the session. (Optional, so lists saved before pinning existed still load.)
    var pinnedFlag: Bool?

    /// Set when its last turn ended on an error. (Optional, for lists saved before this existed.)
    var failedFlag: Bool?

    /// The session stopped on an error (and has not run since): finished, but not well.
    var failed: Bool {
        get { failedFlag ?? false }
        set { failedFlag = newValue ? true : nil }
    }

    /// Pinned sessions are listed first, above any group. A pinned session that closes leaves like any other;
    /// its pin waits (up to 30 days) and comes back with it when it opens again.
    var pinned: Bool {
        get { pinnedFlag ?? false }
        set { pinnedFlag = newValue ? true : nil }
    }

    /// Pinned sessions come first, with no header of their own: this only names them as one run of rows.
    static let pinnedSection = "\u{1}pinned"
    /// The whole list as one run of rows, when it is not shown in groups.
    static let flatSection = "\u{1}all"

    var project: String { (cwd as NSString).lastPathComponent }

    static let failedLabel = "Hit an error"

    /// Its state in words ("Thinking", "Needs you", "Done"; "Stopped on an error").
    var statusLabel: String { failed && status == .done ? Session.failedLabel : status.label }

    /// The title as it is shown: without the backticks Claude puts round names in it.
    var shownTitle: String { title.replacingOccurrences(of: "`", with: "") }

    var kind: SessionKind {
        if sourceOverride == "Chrome" { return .web }
        if sourceOverride == "Claude app" || entrypoint.lowercased().contains("desktop")
            || appBundle.lowercased().contains("anthropic") { return .desktop }
        return .code
    }

    /// A chat of the ChatGPT app, or a Codex session.
    var isOpenAI: Bool { id.hasPrefix(ChatGPTWatcher.idPrefix) }
    /// Apps other than Claude that are listed too.
    static let otherApps: Set<String> = ["ChatGPT", "Codex"]

    /// Where it runs, as the list names it: "CLI" for a terminal, else the name of the app it runs in.
    var groupName: String {
        guard kind == .code else { return kind.label }
        if Self.otherApps.contains(sourceOverride) { return sourceOverride }
        return isEditor ? sourceLabel : kind.label
    }

    /// Section the session is listed under, e.g. "Web · you@example.com".
    var groupLabel: String { account.isEmpty ? groupName : "\(groupName) · \(account)" }

    /// The group in few words, for a row shown outside it (pinned, or in a pop-up): where it runs and the
    /// last part of the account, which is what tells it from the others ("CLI · claude-work").
    var originLabel: String {
        let last = account.components(separatedBy: " · ").last ?? ""
        return last.isEmpty ? groupName : "\(groupName) · \(last)"
    }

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
        if termProgram == "vscode" || entrypoint.lowercased().contains("vscode") { return "Cursor" }
        return "Claude Code"
    }

    var isEditor: Bool { ["Cursor", "VS Code"].contains(sourceLabel) }

    /// A session in the editor's Claude chat panel (not the CLI in its terminal): it has a tab we can open by id.
    var isEditorTab: Bool {
        guard isEditor else { return false }
        if entrypoint.lowercased().contains("vscode") { return true }
        return entrypoint.isEmpty && termProgram.isEmpty
    }

    /// Whether its tab can be in a window of this app. (Until its first hook event, the editor isn't known.)
    func runs(inEditor bundle: String) -> Bool {
        appBundle.isEmpty ? ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"].contains(bundle) : appBundle == bundle
    }

    /// URL scheme the editor registers: cursor:// or vscode://
    var editorScheme: String { sourceLabel == "VS Code" ? "vscode" : "cursor" }

    func elapsed(at now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(since)))
        let text: String
        // (A session that has just finished says so: a bare "now" would read as still going.)
        switch s {
        case ..<60: return status == .done ? "just now" : "now"
        case ..<3600: text = "\(s / 60)m"
        case ..<(48 * 3600): text = "\(s / 3600)h"
        default: text = "\(s / 86400)d"
        }
        return status == .done ? text + " ago" : text
    }

    func matches(_ words: [String]) -> Bool {
        let haystack = [title, project, account, kind.label, sourceLabel, status.label]
            .joined(separator: " ")
        return words.allSatisfy {
            haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

/// The JSON Claude Code sends to every hook on stdin (only the fields we use),
/// plus what the Chrome extension sends.
struct HookPayload: Decodable {
    var sessionId: String?
    var hookEventName: String?
    var cwd: String?
    var prompt: String?
    var message: String?
    /// What kind of notification (hook event "Notification"): "permission_prompt", "idle_prompt", ...
    var notificationType: String?
    var transcriptPath: String?
    // Sent by the Chrome extension (events "ExternalStatus" and "ExternalList").
    var status: String?
    var title: String?
    var url: String?
    var account: String?
    var sessions: [ExternalItem]?
    /// What the Chrome extension says is open in claude.ai tabs (event "ExternalOpen").
    var chats: [String]?
    var code: [String]?
    /// The chat's tab is in front and focused: the user is looking at it.
    var visible: Bool?
    /// "ExternalCode": the Claude Code session on the web that the tab in front shows, if any.
    var seen: String?
    /// "ExternalCode": the version of the Chrome extension that sent it.
    var extensionVersion: String?
    /// "ExternalOpen": which copy of the extension sent it (one per Chrome profile), and when it read its
    /// tabs (milliseconds since 1970).
    var instance: String?
    var takenAt: Double?
    /// "ExternalCode": every session id claude.ai listed, of any age (`sessions` has only the recent ones),
    /// and whether that was all of them (claude.ai gives at most a page).
    var allIds: [String]?
    var complete: Bool?
}

/// One recent claude.ai chat or Claude Code session on the web, as listed by the Chrome extension.
struct ExternalItem: Decodable {
    let id: String
    let title: String?
    let updatedAt: String?
    /// Claude Code on the web only: "working", "blocked" (it waits for you), "completed" or "failed".
    var status: String?
}

struct SessionGroup: Identifiable {
    /// A group has a header with its name; the pinned rows and the one list have none.
    var headed: Bool { label != Session.pinnedSection && label != Session.flatSection }
    let label: String
    let sessions: [Session]
    var id: String { label }

    var waiting: Int { sessions.filter { $0.status == .waiting }.count }
    var thinking: Int { sessions.filter { $0.status == .thinking }.count }
    var unseen: Int { sessions.filter(\.marked).count }
}

final class SessionStore: ObservableObject {
    /// While a copy of the desktop app runs, its sessions active within this long are listed.
    static let window: TimeInterval = 24 * 3600
    /// The desktop app's link that opens one of its own Code sessions: …?session=local_<id>.
    static let desktopSessionLink = "claude://code/continue?session="
    /// Terminal apps that run a script handed to them, so a closed session can be continued there.
    static let scriptTerminals: Set<String> = ["com.googlecode.iterm2", "com.apple.Terminal"]

    @Published private(set) var sessions: [Session] = [] {
        didSet {
            onChange?()
            scheduleSave()
        }
    }
    /// What's typed in the search box.
    @Published var query = "" {
        didSet { onChange?() }
    }
    /// Groups the user folded away (by their label). A folded group shows only its header.
    @Published var folded: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "foldedGroups") ?? []) {
        didSet {
            UserDefaults.standard.set(Array(folded).sorted(), forKey: "foldedGroups")
            onChange?()
        }
    }

    /// Whether the list is split into groups, one per place and account. Off unless asked for: one list.
    @Published var grouped = UserDefaults.standard.bool(forKey: "groupSessions") {
        didSet {
            guard grouped != oldValue else { return }
            UserDefaults.standard.set(grouped, forKey: "groupSessions")
            sessions = sorted(sessions) // (which also lays the list out again)
        }
    }

    /// The run of rows the list shows a session in: its group, the pinned rows above the groups, or,
    /// with no groups, the one list.
    func section(of s: Session) -> String {
        guard grouped else { return Session.flatSection }
        return s.pinned ? Session.pinnedSection : s.groupLabel
    }

    func toggleFold(_ label: String) {
        if folded.contains(label) { folded.remove(label) } else { folded.insert(label) }
    }

    /// Searching looks inside folded groups too. Only a group can be folded: what was folded is
    /// remembered, and comes back with the groups.
    func isFolded(_ label: String) -> Bool {
        grouped && query.isEmpty && label != Session.pinnedSection && folded.contains(label)
    }

    /// How many rows stand under no group header: the pinned ones, or, with no groups, all of them.
    var looseCount: Int { grouped ? sessions.filter(\.pinned).count : sessions.count }

    var onChange: (() -> Void)?
    /// Sessions a browser tab or the desktop app's window has reported on since Juggle started. Those two
    /// repeat where a session stands; a hook event says something happened. So their first report is only
    /// catching up (the session may have finished hours ago) and is not announced; a later change is.
    private var heardFrom: Set<String> = []
    /// When the Chrome extension last listed each Claude Code session on the web. Their state comes from
    /// that list, not from the session's own activity, so a session can be quiet for hours and still be current.
    private var webCodeHeard: [String: Date] = [:]
    /// The Chrome extension's version, as it last said (written to the system log when it changes).
    private var extensionVersion = ""
    /// Called when a session stops working: it finished, hit an error, or needs the user.
    var onNotice: ((Session, String) -> Void)?

    /// Rows the user removed, and when: they stay out until the session has newer activity.
    private var dismissed: [String: Date] = [:]
    /// Sessions that just closed, until when they are not read back in (see `close`). Not a removal by
    /// the user: a closed chat opened again is listed again.
    private var closing: [String: Date] = [:]
    /// The data folders of the desktop app's running copies, until a copy starts or quits.
    private var copyFolders: Set<String>?
    /// Sessions that were working when Juggle last quit. The first look at the disk says if they still are.
    private var wereThinking = Set<String>()
    /// Juggle lists only what is open. What Chrome's claude.ai tabs show ("web-<id>"), as the extension last
    /// said, and when; and what the desktop app's windows show (their keys, "desktop-<id>").
    private var webOpen = Set<String>()
    /// What each copy of the Chrome extension last said its tabs show (one copy per Chrome profile), when
    /// that was heard, and when the copy read its tabs.
    private var webOpenBy: [String: (open: Set<String>, heard: Date, takenAt: Double)] = [:]
    /// Chat rows whose tab closed lately, as they were: a tab showing the chat again brings it back as it was.
    private var closedChats: [String: Session] = [:]
    private var desktopShown = Set<String>()
    /// The Code sessions each running copy of the desktop app lists, by data folder (see `desktopLists`).
    private var desktopCodeLists: [String: [String]] = [:]
    /// Sessions pinned when Juggle last quit and not open again yet: one that opens comes back pinned.
    /// Pins of closed sessions, by `pinKey`, with when each closed: a pin waits for its session to open
    /// again, for up to `pinsWait`.
    private var savedPins: [String: Date] = [:]
    private static let pinsWait: TimeInterval = 30 * 24 * 3600

    /// One session can be listed under more than one id (a cloud session in a Chrome tab, or in the
    /// desktop app): its pin belongs to the session, not to the row.
    static func pinKey(_ id: String) -> String {
        for prefix in ["web-", "desktop-code-"] where id.hasPrefix(prefix) { return String(id.dropFirst(prefix.count)) }
        return id
    }

    /// Whether a session opening again was pinned when it closed (and its pin no longer waits).
    private func takePin(_ id: String) -> Bool { savedPins.removeValue(forKey: Self.pinKey(id)) != nil }
    /// The extension's last list of Code sessions on the web (taken again when a tab opens one of them).
    private var lastWebCode: HookPayload?
    private var scannedOnce = false
    private var housekeeping: Timer?
    private var exitWatch: Timer?
    /// Claude Code sessions whose process was running at the last look (see `watchExits`).
    private var running = Set<String>()
    /// The system tells the moment each running Claude Code process exits (by pid).
    private var exitSources: [pid_t: DispatchSourceProcess] = [:]
    private var saveWork: DispatchWorkItem?
    private let history = HistoryScanner()
    /// The folders where Claude keeps a file per running session (CLI) and its record of each session (the
    /// desktop app): a change there is read within a moment.
    private let folderWatch = FolderWatch()
    private var accounts = AccountBook()
    private var desktopWatcher: DesktopWatcher?
    private var chatGPTWatcher: ChatGPTWatcher?
    private var editorWatcher: EditorWatcher?

    /// A data folder two running copies of the desktop app share (so they share one login), until the user
    /// has acknowledged it. The list shows a card for it.
    @Published private(set) var sharedFolder: String? {
        didSet { onChange?() }
    }

    /// Two copies on one folder: said once per folder.
    func acknowledgeSharedFolder() {
        guard let folder = sharedFolder else { return }
        var seen = UserDefaults.standard.stringArray(forKey: "sharedFolderHintsSeen") ?? []
        seen.append(folder)
        UserDefaults.standard.set(seen, forKey: "sharedFolderHintsSeen")
        checkSharedFolders()
    }

    private func checkSharedFolders() {
        let seen = Set(UserDefaults.standard.stringArray(forKey: "sharedFolderHintsSeen") ?? [])
        let shared = Profiles.sharedFolders(DesktopWatcher.runningCopyFolders()).first { !seen.contains($0) }
        if shared != sharedFolder { sharedFolder = shared }
    }

    /// True while desktop watching is on but Accessibility isn't allowed yet (the panel shows an "Allow" row).
    @Published private(set) var desktopNeedsPermission = false {
        didSet { onChange?() }
    }

    /// Experimental: follow regular chats in the Claude desktop app (needs Accessibility permission).
    @Published var watchDesktop: Bool = UserDefaults.standard.bool(forKey: "watchDesktop") {
        didSet {
            UserDefaults.standard.set(watchDesktop, forKey: "watchDesktop")
            desktopWatcher?.setEnabled(watchDesktop)
            editorWatcher?.setEnabled(watchDesktop)
        }
    }

    init() {
        load()
        housekeeping = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.tidy()
        }
        // (A safety net: a process's exit and a new session file are seen the moment they happen.)
        exitWatch = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.watchExits()
        }
        exitWatch?.tolerance = 3
        // Sessions already on this Mac are listed right away, then the list is refreshed every minute.
        history.onResult = { [weak self] found, book in
            guard let self else { return }
            self.accounts = book
            self.watchProfileFolders()
            self.merge(found, atLaunch: !self.scannedOnce)
            self.scannedOnce = true
            // (Every running session listed has its exit watched, however it came to be listed: a session
            // file read half-written by the folder watch can be read whole by this look.)
            self.watchExits()
        }
        folderWatch.onChange = { [weak self] paths in
            guard let self else { return }
            self.watchProfileFolders()
            // A running-session file changed: a process started or ended, or one went busy or idle (which
            // only matters if a session came or went). A desktop record changed: read it.
            let sessionFiles = paths.allSatisfy { $0.contains("/sessions/") }
            if self.watchExits() || !sessionFiles { self.history.rescanSoon(after: 0.3) }
        }
        watchProfileFolders(lookAgain: false) // (before the first look, so nothing written meanwhile goes unseen)
        history.start()

        let workspace = NSWorkspace.shared.notificationCenter
        // Asleep, the extension can't report: what it last said holds until it can again.
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            for key in self.webOpenBy.keys { self.webOpenBy[key]?.heard = Date() }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == DesktopWatcher.bundleID else { return }
                // (A copy that quits is still listed as running for a moment.)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.desktopCopiesChanged() }
            }
        }
        checkSharedFolders()
        desktopWatcher = DesktopWatcher(store: self)
        desktopWatcher?.onPermissionChange = { [weak self] needs in
            if self?.desktopNeedsPermission != needs { self?.desktopNeedsPermission = needs }
        }
        if watchDesktop { desktopWatcher?.setEnabled(true) }
        editorWatcher = EditorWatcher(store: self)
        editorWatcher?.setEnabled(watchDesktop)
        chatGPTWatcher = ChatGPTWatcher(maxAge: Self.window) { [weak self] in self?.applyChatGPT($0) }
        chatGPTWatcher?.start()
    }

    var waitingCount: Int { sessions.filter { $0.status == .waiting }.count }
    /// How many sessions are working right now.
    var thinkingCount: Int { sessions.filter { $0.status == .thinking }.count }
    /// Sessions that changed while the user wasn't in them.
    var unseenCount: Int { sessions.filter(\.marked).count }

    /// The list as shown: filtered by the search box and, if asked for, grouped by where each session
    /// lives and its account.
    var groups: [SessionGroup] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return runs(of: words.isEmpty ? sessions : sessions.filter { $0.matches(words) })
    }

    /// All the sessions in their groups, whatever is being searched for: what the list's height and its
    /// rows' places go by, so that they hold still while you type.
    var allGroups: [SessionGroup] { runs(of: sessions) }

    private func runs(of shown: [Session]) -> [SessionGroup] {
        var result: [SessionGroup] = []
        var current: [Session] = []
        for s in shown {
            if let first = current.first, section(of: first) != section(of: s) {
                result.append(SessionGroup(label: section(of: first), sessions: current))
                current = []
            }
            current.append(s)
        }
        if let first = current.first { result.append(SessionGroup(label: section(of: first), sessions: current)) }
        return result
    }

    /// How many rows each group has room for (none when folded), whatever the search leaves of it.
    /// The rows under no header are not a group: see `looseCount`.
    var groupSizes: [Int] {
        guard grouped else { return [] }
        var sizes: [Int] = []
        var last: String?
        for s in sessions where !s.pinned {
            let rows = isFolded(s.groupLabel) ? 0 : 1 // a search opens folded groups, and needs the room
            if s.groupLabel == last { sizes[sizes.count - 1] += rows } else { sizes.append(rows) }
            last = s.groupLabel
        }
        return sizes
    }

    // MARK: - Events from the hook and the Chrome extension

    func handle(body: Data, headers: [String: String]) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let p = try? decoder.decode(HookPayload.self, from: body) else {
            NSLog("Juggle: could not read hook payload")
            return
        }
        let event = p.hookEventName ?? headers["x-hook-event"] ?? ""
        let now = Date()

        if event == "ExternalList" {
            mergeExternalList(p)
            return
        }
        if event == "ExternalCode" {
            lastWebCode = p
            mergeWebCode(p)
            return
        }
        if event == "ExternalOpen" {
            applyWebOpen(p)
            return
        }
        guard let id = p.sessionId, !id.isEmpty else { return }
        // Version 0.2 of the browser extension named rows after the tab, not the chat, with the tab's
        // title. Until the extension is reloaded it keeps sending them: they are not listed.
        if id.hasPrefix("chrome-") { return }
        // Scripted runs (claude -p, the SDKs) aren't sessions someone sits in.
        if event != "ExternalStatus", (headers["x-entrypoint"] ?? "").lowercased().hasPrefix("sdk") { return }

        switch event {
        case "SessionStart":
            // A session that was just opened: list it before its first message.
            let known = sessions.contains { $0.id == id }
            upsert(id, payload: p, headers: headers, now: now) { s in
                if !known { s.status = .done }
            }
            history.rescanSoon()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.watchExits() }
        case "UserPromptSubmit":
            upsert(id, payload: p, headers: headers, now: now) { s in
                // Until Claude names the session, show the first line of the first message.
                if s.titleSource == .placeholder, let prompt = p.prompt, !Self.titleFrom(prompt).isEmpty {
                    s.title = Self.titleFrom(prompt)
                    s.titleSource = .prompt
                }
                s.status = .thinking
                s.failed = false
            }
            history.rescanSoon()
        case "PreToolUse", "PostToolUse":
            // A working session reports every tool it uses. A report that changes nothing that shows is
            // let pass, so the list is not sorted, drawn and saved again many times a second. (A session
            // counts as stalled after minutes of silence, so its clock need not be exact.)
            if let s = sessions.first(where: { $0.id == id }), s.status == .thinking, !s.failed,
               now.timeIntervalSince(s.lastUpdate) < 60 { return }
            update(id, payload: p, headers: headers, now: now) { s in
                s.status = .thinking
                s.failed = false
            }
        case "Notification":
            switch p.notificationType {
            case "permission_prompt"?, "elicitation_dialog"?, "elicitation_url_dialog"?, "agent_needs_input"?:
                upsert(id, payload: p, headers: headers, now: now) { s in s.status = .waiting }
            case "idle_prompt"?:
                // "Finished about a minute ago and nothing typed since": no question. If the session
                // still shows as working, its turn was interrupted (that sends no "Stop"): it is over,
                // and the user, who stopped it, knows.
                settle(id, payload: p, headers: headers, now: now)
            case .some:
                return // signed in, a background agent finished, ...: nothing that waits for the user
            case nil:
                // A Claude Code that does not say which kind. "Claude is waiting for your input" comes
                // about a minute after a turn: not a question, so a finished session stays as it is.
                let msg = (p.message ?? "").lowercased()
                if msg.contains("waiting for your input") {
                    settle(id, payload: p, headers: headers, now: now)
                    return
                }
                upsert(id, payload: p, headers: headers, now: now) { s in s.status = .waiting }
            }
        case "Interrupt":
            settle(id, payload: p, headers: headers, now: now)
        case "Stop":
            update(id, payload: p, headers: headers, now: now) { s in
                s.status = .done
                s.failed = false
            }
            history.rescanSoon() // Claude may have just named or renamed the session
        case "StopFailure":
            // The turn ended on an error (for example the API refused the request).
            update(id, payload: p, headers: headers, now: now, note: Session.failedLabel) { s in
                s.status = .done
                s.failed = true
            }
        case "SessionEnd":
            // Closed (its tab or terminal was closed, or it exited): it leaves the list, pinned or not, and
            // comes back only if it is resumed.
            ended(id, at: now)
        case "ExternalClosed":
            // The last Chrome tab showing a claude.ai chat was closed: the same as above, for a chat.
            ended(id, at: now)
        case "ExternalStatus":
            // A claude.ai tab in Chrome: the extension sends its status, title and URL directly.
            let status: SessionStatus
            switch p.status {
            case "thinking": status = .thinking
            case "waiting": status = .waiting
            default: status = .done
            }
            if staysRemoved(id, status: status) { return }
            // The same chat open in the Claude app has its row already: the tab only tells its status.
            let twin = "desktop-" + id.dropFirst("web-".count)
            if id.hasPrefix("web-"), sessions.contains(where: { $0.id == twin }) {
                upsert(twin, payload: p, headers: headers, now: now, hooked: false, seen: p.visible == true) { s in
                    s.status = status
                }
                return
            }
            upsert(id, payload: p, headers: headers, now: now, hooked: false, seen: p.visible == true) { s in
                s.status = status
                Self.setExternalTitle(&s, p.title ?? "")
                if let u = p.url, u.hasPrefix("https://claude.ai/") { s.url = u }
                if let a = p.account, !a.isEmpty { s.account = a }
                s.sourceOverride = "Chrome"
            }
        default:
            break
        }
    }

    /// The Chrome extension's list of the account's recent chats.
    private func mergeExternalList(_ p: HookPayload) {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var shownElsewhere: Set<String> = []
        let found: [ScannedSession] = (p.sessions ?? []).prefix(300).compactMap { item in
            guard !item.id.isEmpty, item.id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
                  let stamp = item.updatedAt,
                  let date = withFraction.date(from: stamp) ?? plain.date(from: stamp) else { return nil }
            // A chat opened in the Claude desktop app is listed from there already: one row for it.
            if sessions.contains(where: { $0.id == "desktop-\(item.id)" }) {
                shownElsewhere.insert("web-\(item.id)")
                return nil
            }
            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return ScannedSession(
                id: "web-\(item.id)",
                title: title.isEmpty ? "New chat" : title,
                titleSource: title.isEmpty ? .placeholder : .claude,
                lastActivity: date,
                account: p.account ?? "",
                sourceOverride: "Chrome",
                url: "https://claude.ai/chat/\(item.id)"
            )
        }
        if !shownElsewhere.isEmpty { sessions.removeAll { shownElsewhere.contains($0.id) } }
        merge(found)
    }

    /// The Chrome extension's list of the account's Claude Code sessions on the web (claude.ai/code),
    /// each with its state. It comes every half minute, so a session's state is kept up to date from it.
    private func mergeWebCode(_ p: HookPayload) {
        if let v = p.extensionVersion, v != extensionVersion {
            extensionVersion = v
            NSLog("Juggle: Chrome extension %@", v)
            // (Readable with `defaults read io.github.francisziv.juggle chromeExtensionVersion`.)
            UserDefaults.standard.set(v, forKey: "chromeExtensionVersion")
        }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var states: [String: (SessionStatus, Bool, Date)] = [:]
        var shownElsewhere: Set<String> = []
        // The running copy of the desktop app signed in to this account: its cloud Code sessions are that
        // copy's sessions, listed while it runs, as its sessions on disk are.
        let account = p.account ?? ""
        let copies = runningDesktopFolders()
        let cloudCopy = account.isEmpty ? nil : copies.sorted().first { folder in
            var labels = desktopWatcher?.accountsOfCopies(usingFolder: folder) ?? []
            if labels.isEmpty, let known = accounts.byDataDir[folder] { labels = [known] }
            return labels.contains { $0 == account || $0.hasPrefix(account + " · ") }
        }
        let now = Date()
        var finishedOutOfCopy: [String] = []
        let found: [ScannedSession] = (p.sessions ?? []).prefix(300).compactMap { item in
            guard item.id.hasPrefix("session_"), item.id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
                  let stamp = item.updatedAt,
                  let date = withFraction.date(from: stamp) ?? plain.date(from: stamp) else { return nil }
            let status: SessionStatus
            switch item.status {
            case "working": status = .thinking
            case "blocked": status = .waiting
            default: status = .done
            }
            // A session opened in the Claude desktop app is listed from there already: one row for it.
            if let here = sessions.first(where: { $0.kind != .web && ($0.url.hasSuffix(item.id) || $0.desktopKey.hasSuffix(item.id)) }) {
                shownElsewhere.insert("web-\(item.id)")
                // The copy of the desktop app showing it is signed in to the account claude.ai lists it under.
                desktopWatcher?.learnAccount(account, from: here.desktopKey.isEmpty ? here.id : here.desktopKey)
                // A cloud session no window shows: claude.ai says how it stands (a window, when one shows
                // it, says so itself). Finished and of no running copy, it was only listed for its work.
                if Self.isCloudCode(here), !desktopShown.contains(here.id),
                   here.desktopKey.isEmpty || !desktopShown.contains(here.desktopKey) {
                    if status == .done, !inRunningCopy(here, copies) {
                        finishedOutOfCopy.append(here.id)
                    } else {
                        states[here.id] = (status, item.status == "failed", date)
                    }
                }
                return nil
            }
            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !webOpen.contains("web-\(item.id)") {
                // Not in a tab: listed as a session of the desktop copy on this account (last 24 hours), or not at all.
                guard let cloudCopy, now.timeIntervalSince(date) < Self.window else { return nil }
                let id = "desktop-code-\(item.id)"
                states[id] = (status, item.status == "failed", date)
                return ScannedSession(
                    id: id,
                    title: title.isEmpty ? "New session" : title,
                    titleSource: title.isEmpty ? .placeholder : .claude,
                    lastActivity: date,
                    account: account,
                    sourceOverride: "Claude app",
                    url: "claude://claude.ai/epitaxy/\(item.id)",
                    dataDir: cloudCopy
                )
            }
            states["web-\(item.id)"] = (status, item.status == "failed", date)
            webCodeHeard["web-\(item.id)"] = Date()
            return ScannedSession(
                id: "web-\(item.id)",
                title: title.isEmpty ? "New session" : title,
                titleSource: title.isEmpty ? .placeholder : .claude,
                lastActivity: date,
                account: p.account ?? "",
                sourceOverride: "Chrome",
                url: "https://claude.ai/code/\(item.id)"
            )
        }
        if !shownElsewhere.isEmpty { sessions.removeAll { shownElsewhere.contains($0.id) } }
        for id in finishedOutOfCopy { close(id, at: now) }
        merge(found)

        // A cloud session claude.ai no longer lists, however old, was deleted or archived: it leaves, pin
        // and all, unless a window of the desktop app shows it this moment. (Only from a whole list: one
        // page of it may leave some out. One that only got old leaves the way the others do, keeping its pin.)
        if !account.isEmpty, p.complete == true, let all = p.allIds {
            let ids = Set(all.map { "desktop-code-\($0)" })
            let gone = Set(sessions.lazy.filter { s in
                s.id.hasPrefix("desktop-code-session_") && !ids.contains(s.id) && !self.desktopShown.contains(s.id)
                    && (s.account == account || s.account.hasPrefix(account + " · "))
            }.map(\.id))
            if !gone.isEmpty {
                sessions.removeAll { gone.contains($0.id) }
                for id in gone { savedPins[Self.pinKey(id)] = nil }
                scheduleSave()
            }
        }

        var list = sessions
        var notices: [Session] = []
        for i in list.indices {
            var s = list[i]
            guard let (status, failed, date) = states[s.id] else { continue }
            let before = s.status
            if s.status != status || s.failed != failed {
                s.status = status
                s.failed = failed
                s.since = max(s.since, date)
                s.lastUpdate = max(s.lastUpdate, date)
            }
            // Only news is announced: what Juggle hears first is how things stand, not something that happened.
            if Self.markStopped(&s, before: before), heardFrom.contains(s.id) { notices.append(s) }
            heardFrom.insert(s.id)
            if p.seen.map({ "web-\($0)" }) == s.id { s.unseen = false }
            list[i] = s
        }
        let result = sorted(list)
        if result != sessions { sessions = result }
        for s in notices { onNotice?(s, s.statusLabel) }
    }

    /// Chat titles come from Claude; "New chat" is only a stand-in until the chat has one.
    private static func setExternalTitle(_ s: inout Session, _ raw: String) {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isStandIn = title.isEmpty || ["claude", "claude chat", "new chat"].contains(title.lowercased())
        if !isStandIn {
            s.title = title
            s.titleSource = .claude
        } else if s.title.isEmpty {
            s.title = "New chat"
        }
    }

    /// `seen`: the user is looking at the session right now, so its changes aren't "unseen".
    private func upsert(_ id: String, payload p: HookPayload, headers: [String: String], now: Date,
                        hooked: Bool = true, seen: Bool = false, _ change: (inout Session) -> Void) {
        dismissed[id] = nil
        var list = sessions
        var s: Session
        let index = list.firstIndex { $0.id == id }
        if let index {
            s = list[index]
        } else {
            s = Session(id: id, title: "", cwd: p.cwd ?? "", appBundle: "", termProgram: "",
                        status: .thinking, since: now, lastUpdate: now)
            s.pinned = takePin(id)
        }
        if hooked { fill(&s, from: p, headers: headers) }

        let before = s.status
        change(&s)
        if s.status != before { s.since = now }
        s.lastUpdate = now
        if s.title.isEmpty { s.title = s.project.isEmpty ? "Claude session" : s.project }
        let stopped = Self.markStopped(&s, before: index == nil ? nil : before)
        if seen { s.unseen = false }

        if let index { list[index] = s } else { list.append(s) }
        sessions = sorted(list)
        if stopped, hooked || heardFrom.contains(s.id) { onNotice?(s, s.status.label) }
        if !hooked { heardFrom.insert(s.id) }
    }

    /// What a hook event says about where its session runs. A session first listed from disk has none of it
    /// yet: its first hook event fills it in.
    private func fill(_ s: inout Session, from p: HookPayload, headers: [String: String]) {
        s.hooked = true
        if s.cwd.isEmpty, let cwd = p.cwd { s.cwd = cwd }
        if s.appBundle.isEmpty, let b = headers["x-app-bundle"], !b.isEmpty { s.appBundle = b }
        remember(terminal: headers["x-app-bundle"])
        if s.termProgram.isEmpty, let t = headers["x-term-program"], !t.isEmpty { s.termProgram = t }
        if let e = headers["x-entrypoint"], !e.isEmpty { s.entrypoint = e }
        if let path = p.transcriptPath, let range = path.range(of: "/projects/", options: .backwards) {
            s.configDir = Profiles.shared.saw(.cli, String(path[..<range.lowerBound]))
            if s.account.isEmpty { s.account = accounts.byConfigDir[s.configDir] ?? "" }
        }
    }

    /// The session's turn is over without an answer to announce (the user interrupted it): a working
    /// session becomes a finished one, quietly. Any other is left as it is.
    private func settle(_ id: String, payload p: HookPayload, headers: [String: String], now: Date) {
        guard let i = sessions.firstIndex(where: { $0.id == id }), sessions[i].status == .thinking else { return }
        var list = sessions
        fill(&list[i], from: p, headers: headers)
        list[i].status = .done
        list[i].failed = false
        list[i].since = now
        list[i].lastUpdate = now
        sessions = sorted(list)
    }

    private func update(_ id: String, payload p: HookPayload, headers: [String: String], now: Date,
                        note: String? = nil, _ change: (inout Session) -> Void) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        var list = sessions
        var s = list[i]
        fill(&s, from: p, headers: headers)
        let before = s.status
        change(&s)
        if s.status != before { s.since = now }
        s.lastUpdate = now
        let stopped = Self.markStopped(&s, before: before)
        list[i] = s
        sessions = sorted(list)
        if stopped { onNotice?(s, note ?? s.status.label) }
    }

    /// True when the session just stopped working: it now needs the user, or it was running and ended.
    /// Such a session is marked unseen until the user goes to it; one that is working again was clearly seen.
    /// `before` is nil for a session that was just added to the list.
    private static func markStopped(_ s: inout Session, before: SessionStatus?) -> Bool {
        let nowWaiting = s.status == .waiting && before != .waiting
        let finished = s.status == .done && before == .thinking
        if nowWaiting || finished {
            s.unseen = true
            return true
        }
        if s.status == .thinking { s.unseen = false }
        return false
    }

    /// Pinned first. Then, if the list is in groups, those in a steady order (kind, then account).
    /// Inside a group, or in the one list: needs you, running, then newest first.
    private func sorted(_ list: [Session]) -> [Session] {
        let grouped = grouped
        return list.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            if grouped {
                if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
                let x = a.account.lowercased(), y = b.account.lowercased()
                if x != y { return x < y }
                if a.account != b.account { return a.account < b.account }
                if a.groupName != b.groupName { return a.groupName < b.groupName }
            }
            if a.status.rank != b.status.rank { return a.status.rank < b.status.rank }
            if a.since != b.since { return a.since > b.since }
            return a.id < b.id
        }
    }

    /// First line of the first prompt, trimmed to a short title (shown until Claude names the session).
    static func titleFrom(_ prompt: String) -> String {
        let line = prompt
            .split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.count > 46 ? String(clean.prefix(45)) + "…" : clean
    }

    // MARK: - Sessions found on this Mac or listed by the extension

    /// Adds sessions that are open but not listed yet (as finished), and refreshes the title and account of
    /// those that are. What is not open is not added: see the test where new rows are made.
    /// At launch, a session Claude Code reports as working is listed as "Thinking" straight away;
    /// after that, its hooks are the ones that say when it starts and stops.
    func merge(_ found: [ScannedSession], atLaunch: Bool = false) {
        let now = Date()
        var list = sessions
        let live = Set(liveSessions(in: HistoryScanner.configDirs()).map(\.id))
        let copies = runningDesktopFolders()
        for f in found {
            if let until = closing[f.id], now < until { continue }
            if let at = dismissed[f.id] {
                if f.lastActivity <= at { continue }
                dismissed[f.id] = nil // active again since it was removed
            }
            if let i = list.firstIndex(where: { $0.id == f.id }) {
                var s = list[i]
                if !f.title.isEmpty, f.titleSource.rawValue >= s.titleSource.rawValue {
                    s.title = f.title
                    s.titleSource = f.titleSource
                }
                if !f.account.isEmpty { s.account = f.account }
                if s.cwd.isEmpty { s.cwd = f.cwd }
                if s.entrypoint.isEmpty { s.entrypoint = f.entrypoint }
                if s.url.isEmpty || f.url.hasPrefix(Self.desktopSessionLink) { s.url = f.url }
                if s.desktopKey.isEmpty { s.desktopKey = f.desktopKey }
                if !f.sourceOverride.isEmpty { s.sourceOverride = f.sourceOverride }
                if !f.configDir.isEmpty { s.configDir = f.configDir }
                if !f.dataDir.isEmpty { s.dataDir = f.dataDir }
                if s.status == .done, f.lastActivity > s.lastUpdate {
                    s.lastUpdate = f.lastActivity
                    s.since = f.lastActivity
                }
                if atLaunch, f.busy, s.status == .done, wereThinking.contains(s.id) {
                    s.status = .thinking
                    s.lastUpdate = now
                }
                list[i] = s
            } else {
                // Only what is open is listed: a running process, a window or a tab showing it.
                // (The desktop app counts as open on all its sessions of the last 24 hours while it runs.)
                let inCopy = !f.dataDir.isEmpty && copies.contains(f.dataDir) && now.timeIntervalSince(f.lastActivity) < Self.window
                guard inCopy || live.contains(f.id) || webOpen.contains(f.id) || desktopShown.contains(f.id)
                        || (!f.desktopKey.isEmpty && desktopShown.contains(f.desktopKey)) else { continue }
                var s = Session(id: f.id, title: f.title, cwd: f.cwd, appBundle: "", termProgram: "",
                                status: .done, since: f.lastActivity, lastUpdate: f.lastActivity)
                s.pinned = takePin(f.id)
                // A window of the app showing it was listed first, under the window's key: this row is it.
                if !f.desktopKey.isEmpty, let w = list.firstIndex(where: { $0.id == f.desktopKey }) {
                    let window = list.remove(at: w)
                    s.pinned = s.pinned || window.pinned
                    s.status = window.status
                    s.since = window.since
                    s.lastUpdate = window.lastUpdate
                    s.unseen = window.unseen
                }
                s.titleSource = f.titleSource
                s.entrypoint = f.entrypoint
                s.url = f.url
                s.desktopKey = f.desktopKey
                s.sourceOverride = f.sourceOverride
                s.account = f.account
                s.configDir = f.configDir
                s.dataDir = f.dataDir
                if s.title.isEmpty { s.title = s.project.isEmpty ? "Claude session" : s.project }
                if atLaunch, f.busy {
                    s.status = .thinking
                    s.lastUpdate = now
                }
                list.append(s)
            }
        }
        if atLaunch { wereThinking = [] }
        Self.dropWindowTwins(&list)
        // Chats seen in a desktop app window learn their account once the accounts are known.
        // (A copy whose account is known from what it shows says better than its folder, which two copies
        // signed in to different accounts can share.)
        // (So do Claude Code sessions the app started: they run on the app's account, not the config folder's.)
        for i in list.indices where list[i].kind == .desktop && !list[i].dataDir.isEmpty {
            let key = list[i].desktopKey.isEmpty ? list[i].id : list[i].desktopKey
            if let label = desktopWatcher?.account(of: key) ?? accounts.byDataDir[list[i].dataDir],
               !label.isEmpty { list[i].account = label }
        }
        let result = sorted(list)
        if result != sessions { sessions = result }
    }

    // MARK: - Actions

    /// Removes a row. It comes back only if the session has new activity.
    func remove(_ id: String) { dismiss { $0.id == id } }

    func togglePin(_ id: String) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        var list = sessions
        list[i].pinned.toggle()
        savedPins[Self.pinKey(id)] = nil
        sessions = sorted(list)
    }

    /// Pinned sessions are kept: pinning says "I want this one around". So are those that finished
    /// without your having looked at them: clearing is for what you are done with.
    func clearDone() {
        dismiss { $0.status == .done && !$0.pinned && !$0.unseen }
    }

    /// Removes every row, pinned ones too. Each comes back only if its session has new activity.
    func clearAll() { dismiss { _ in true } }

    private func dismiss(where shouldRemove: (Session) -> Bool) {
        let now = Date()
        for s in sessions where shouldRemove(s) { dismissed[s.id] = now }
        sessions.removeAll(where: shouldRemove)
        // At once, not a second later: a removal should hold even if Juggle is stopped right after.
        saveNow()
    }

    /// A session that ended. Its process may run a moment past its SessionEnd hook, and a look at the
    /// disk then would list it again: for a few seconds it is not read back in.
    private func close(_ id: String, at now: Date) {
        guard let s = sessions.first(where: { $0.id == id }) else { return }
        keepPins(of: [s])
        closing = closing.filter { $0.value > now }
        closing[id] = now.addingTimeInterval(10)
        sessions.removeAll { $0.id == id }
    }

    /// Every few seconds: a Claude Code session whose process was running and is gone has ended, even if
    /// its SessionEnd hook never came (closing its tab in an editor such as Cursor or VS Code stops the
    /// process without it). It is closed like an ended one. Only sessions seen running while Juggle is open.
    /// Returns whether the set of running sessions changed.
    @discardableResult
    private func watchExits() -> Bool {
        let found = liveSessions(in: HistoryScanner.configDirs())
        let live = Set(found.map(\.id))
        let now = Date()
        for id in running.subtracting(live) { ended(id, at: now) }
        let changed = live != running
        let appeared = !live.subtracting(running).isEmpty // (one that began during a look is missing from it)
        running = live
        if appeared { history.rescanSoon(after: 0.3) }
        // Each running process gets an exit watch, so its row goes the moment it ends, not at the next look.
        for (_, pid) in found where exitSources[pid] == nil {
            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            source.setEventHandler { [weak self] in
                guard let self else { return }
                self.exitSources[pid]?.cancel()
                self.exitSources[pid] = nil
                // (Whichever session the process had by then: `/clear` starts a new one in the same process.)
                self.watchExits()
            }
            exitSources[pid] = source
            source.resume()
        }
        for (pid, source) in exitSources where !found.contains(where: { $0.pid == pid }) && kill(pid, 0) != 0 {
            source.cancel()
            exitSources[pid] = nil
        }
        return changed
    }

    /// A session whose tab or process is gone: it leaves the list (see `close`), pinned or not. One that a
    /// window of the desktop app still shows is open there: it stays, finished, until the window moves on.
    private func ended(_ id: String, at now: Date) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        let s = sessions[i]
        guard desktopShown.contains(s.id) || (!s.desktopKey.isEmpty && desktopShown.contains(s.desktopKey))
                || inRunningCopy(s, runningDesktopFolders()) else {
            return close(id, at: now)
        }
        guard s.status != .done else { return }
        var list = sessions
        list[i].status = .done
        list[i].since = now
        sessions = sorted(list)
        scheduleSave()
    }

    /// Watches every known profile's folder of running sessions and folders of session records.
    private func watchProfileFolders(lookAgain: Bool = true) {
        // Each profile's session folders, those that exist (the watch skips the others). One made later is
        // watched from the next look, within a minute; meanwhile hooks and the app's windows tell of its
        // sessions. (Watching the profile itself until then would mean every file the app writes, caches
        // and all.)
        let cli = HistoryScanner.configDirs().map { $0 + "/sessions" }
        let desktop = Profiles.shared.desktopFolders().flatMap {
            [$0 + "/claude-code-sessions", $0 + "/local-agent-mode-sessions"]
        }
        // Folders that started being watched may have changed before, and a change made while one watch
        // gave way to the next was seen by neither: look again.
        if folderWatch.watch(cli + desktop), lookAgain { history.rescanSoon(after: 0.3) }
    }

    /// The data folders (real paths) of the desktop app's copies running now.
    private func runningDesktopFolders() -> Set<String> {
        if let copyFolders { return copyFolders }
        let folders = Set(DesktopWatcher.runningCopyFolders())
        copyFolders = folders
        return folders
    }

    /// A session of the desktop app is listed while the copy it belongs to runs: every session of that
    /// copy active in the last 24 hours, whichever its windows show.
    private func inRunningCopy(_ s: Session, _ folders: Set<String>) -> Bool {
        s.kind == .desktop && !s.dataDir.isEmpty && folders.contains(s.dataDir)
    }

    /// A copy of the desktop app quit: its sessions leave the list (a Code session whose process still runs
    /// stays until that ends). A copy that started: its sessions are read now.
    private func desktopCopiesChanged() {
        copyFolders = nil // (read again below; a copy on a folder never seen before is learned there)
        checkSharedFolders()
        history.rescanSoon(after: 0.3)
        let folders = runningDesktopFolders()
        let live = Set(liveSessions(in: HistoryScanner.configDirs()).map(\.id))
        let gone = sessions.filter { $0.kind == .desktop && !$0.dataDir.isEmpty && !folders.contains($0.dataDir) && !live.contains($0.id) }
        guard !gone.isEmpty else { return }
        keepPins(of: gone)
        let ids = Set(gone.map(\.id))
        sessions.removeAll { ids.contains($0.id) }
    }

    /// Closed sessions that were pinned: the pin waits for the session to open again.
    private func keepPins(of closed: [Session]) {
        for s in closed where s.pinned { savedPins[Self.pinKey(s.id)] = Date() }
    }

    /// The Chrome extension's list of what claude.ai tabs show. A chat or Code session no tab shows any more
    /// was closed; one a tab shows is open, and listed.
    private func applyWebOpen(_ p: HookPayload) {
        if let v = p.extensionVersion, v != extensionVersion {
            extensionVersion = v
            UserDefaults.standard.set(v, forKey: "chromeExtensionVersion")
        }
        let instance = p.instance ?? ""
        let takenAt = p.takenAt ?? 0
        // (Reports can cross on the way: an older one than the last heard from this copy is old news.)
        if let before = webOpenBy[instance], takenAt < before.takenAt { return }
        let chats = (p.chats ?? []).filter { $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }
        let code = (p.code ?? []).filter { $0.hasPrefix("session_") && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } }
        webOpenBy[instance] = (Set(chats.map { "web-\($0)" } + code.map { "web-\($0)" }), Date(), takenAt)
        followWebOpen(newChats: chats)
    }

    /// What Chrome's tabs show, across every copy of the extension heard from lately (one per Chrome profile):
    /// web rows no tab shows leave, chats a tab shows are listed.
    private func followWebOpen(newChats chats: [String] = []) {
        let now = Date()
        // A copy not heard from for 90 seconds (its Chrome profile closed, Chrome quit) shows nothing.
        webOpenBy = webOpenBy.filter { now.timeIntervalSince($0.value.heard) < 90 }
        let open = webOpenBy.values.reduce(into: Set<String>()) { $0.formUnion($1.open) }
        let codeChanged = open.filter { $0.hasPrefix("web-session_") } != webOpen.filter { $0.hasPrefix("web-session_") }
        webOpen = open
        var list = sessions
        let closed = list.filter { $0.kind == .web && !open.contains($0.id) }
        keepPins(of: closed)
        for s in closed { closedChats[s.id] = s }
        if closedChats.count > 200 { closedChats = closedChats.filter { now.timeIntervalSince($0.value.lastUpdate) < Self.window } }
        list.removeAll { $0.kind == .web && !open.contains($0.id) }
        // A chat whose tab is open but quiet (Juggle just started, the Mac woke): listed now, as it was when
        // last seen if it was, else named by its page in a moment. (Open in the desktop app too, it has its row
        // there: one row per chat.)
        for chat in chats where open.contains("web-\(chat)")
            && !list.contains(where: { $0.id == "web-\(chat)" || $0.id == "desktop-\(chat)" })
            && dismissed["web-\(chat)"] == nil {
            var s = closedChats.removeValue(forKey: "web-\(chat)")
                ?? Session(id: "web-\(chat)", title: "New chat", cwd: "", appBundle: "", termProgram: "",
                           status: .done, since: now, lastUpdate: now)
            s.status = s.status == .thinking ? .done : s.status
            s.sourceOverride = "Chrome"
            s.url = "https://claude.ai/chat/\(chat)"
            s.pinned = takePin(s.id)
            list.append(s)
        }
        dropGoneFromApp(&list)
        let result = sorted(list)
        if result != sessions { sessions = result }
        if codeChanged, let last = lastWebCode { mergeWebCode(last) }
    }

    /// The Code sessions each running copy of the desktop app lists, by data folder (see `DesktopWatcher.goneFromApp`).
    func desktopLists(_ lists: [String: [String]]) {
        guard lists != desktopCodeLists else { return }
        desktopCodeLists = lists
        var list = sessions
        dropGoneFromApp(&list)
        if list != sessions { sessions = list }
    }

    /// Takes out the desktop app's Code sessions that the app itself no longer has (see `DesktopWatcher.goneFromApp`).
    /// A pin waits for the session, as when it closes.
    private func dropGoneFromApp(_ list: inout [Session]) {
        guard !desktopCodeLists.isEmpty else { return }
        let gone = list.filter { s in
            let shown = desktopShown.contains(s.id) || (!s.desktopKey.isEmpty && desktopShown.contains(s.desktopKey))
            return DesktopWatcher.goneFromApp(s, appList: desktopCodeLists[s.dataDir], shownNow: shown)
        }
        guard !gone.isEmpty else { return }
        keepPins(of: gone)
        let ids = Set(gone.map(\.id))
        list.removeAll { ids.contains($0.id) }
    }

    /// What the desktop app's windows show now (their keys). A session no window shows any more was closed
    /// there, unless its Claude Code process still runs (it is still working: it goes when that ends).
    func desktopShows(_ keys: Set<String>) {
        guard keys != desktopShown else { return }
        let left = desktopShown.subtracting(keys)
        let new = !keys.subtracting(desktopShown).isEmpty
        desktopShown = keys
        if new { history.rescanSoon() } // the app's own record of a session that just showed up
        guard !left.isEmpty else { return }
        let live = Set(liveSessions(in: HistoryScanner.configDirs()).map(\.id))
        let copies = runningDesktopFolders()
        let gone = sessions.filter { s in
            if inRunningCopy(s, copies) { return false } // listed while its copy runs, shown or not
            let shownBefore = left.contains(s.id) || (!s.desktopKey.isEmpty && left.contains(s.desktopKey))
            let shownNow = keys.contains(s.id) || (!s.desktopKey.isEmpty && keys.contains(s.desktopKey))
            // A Code session in the cloud that is still working or asking: claude.ai keeps saying how it
            // goes (see `mergeWebCode`), and it stays until it settles.
            let cloudBusy = Self.isCloudCode(s) && s.status != .done
            return shownBefore && !shownNow && !live.contains(s.id) && !cloudBusy
        }
        guard !gone.isEmpty else { return }
        keepPins(of: gone)
        sessions.removeAll { s in gone.contains { $0.id == s.id } }
        scheduleSave()
    }

    /// A Claude Code session running in the cloud, seen in a window of the desktop app.
    private static func isCloudCode(_ s: Session) -> Bool {
        s.id.hasPrefix("desktop-code-session_") || s.desktopKey.hasPrefix("desktop-code-session_")
    }

    /// A report from a Chrome tab or a desktop app window about a row the user removed. Those report
    /// every chat they show, again each time Juggle starts, "done" included; only a chat that works or
    /// asks for something has new activity, and brings its row back.
    private func staysRemoved(_ id: String, status: SessionStatus) -> Bool {
        dismissed[id] != nil && status == .done
    }

    func requestDesktopPermission() { desktopWatcher?.requestPermission() }

    func saveDesktopDebugSnapshot() { desktopWatcher?.saveDebugSnapshot() }

    func removeAll(where shouldRemove: (Session) -> Bool) {
        keepPins(of: sessions.filter(shouldRemove))
        sessions.removeAll(where: shouldRemove)
    }

    /// Status from a watcher inside this app (the Claude desktop app watcher).
    /// `seen`: that window is in front, so the user is looking at the session.
    func applyExternal(id: String, status: SessionStatus, title: String, url: String, source: String,
                       dataDir: String = "", account: String? = nil, seen: Bool = false) {
        // A Code session in the desktop app is usually listed already, from its hooks or from the app's own
        // records on disk. Then the window only adds what it knows (how to bring it forward), not a second row.
        let prefix = "desktop-code-"
        if id.hasPrefix(prefix) {
            let raw = String(id.dropFirst(prefix.count))
            let match = sessions.firstIndex { $0.id == raw || raw.hasSuffix($0.id) || $0.desktopKey == id }
                ?? sessions.firstIndex {
                    $0.kind == .desktop && !$0.id.hasPrefix("desktop-") && !title.isEmpty && $0.title == title
                        && ($0.dataDir.isEmpty || dataDir.isEmpty || $0.dataDir == dataDir)
                }
            if let i = match {
                var list = sessions
                var s = list[i]
                s.desktopKey = id
                if !s.url.hasPrefix(Self.desktopSessionLink) { s.url = url }
                // Hooks know the status better; without them (Cowork), the window is all we have.
                let before = s.status
                if !s.hooked, s.status != status {
                    s.status = status
                    s.since = Date()
                    s.lastUpdate = Date()
                }
                let stopped = Self.markStopped(&s, before: before)
                if seen { s.unseen = false }
                list[i] = s
                Self.dropWindowTwins(&list)
                let result = sorted(list)
                if result != sessions { sessions = result }
                if stopped, heardFrom.contains(s.id) { onNotice?(s, s.status.label) }
                heardFrom.insert(s.id)
                return
            }
        }
        // (A Code session's row may be listed, and removed, under its own id rather than the window's.)
        if staysRemoved(id, status: status)
            || id.hasPrefix(prefix) && staysRemoved(String(id.dropFirst(prefix.count)), status: status) { return }
        var p = HookPayload()
        p.sessionId = id
        upsert(id, payload: p, headers: [:], now: Date(), hooked: false, seen: seen) { s in
            s.status = status
            Self.setExternalTitle(&s, title)
            s.url = url
            s.sourceOverride = source
            if !dataDir.isEmpty {
                s.dataDir = dataDir
                s.account = account ?? self.accounts.byDataDir[dataDir] ?? s.account
            }
        }
        // The same chat or Code session listed from claude.ai in Chrome ("web-<id>") is this row now.
        let web = "web-" + (id.hasPrefix(prefix) ? id.dropFirst(prefix.count) : id.dropFirst("desktop-".count))
        if sessions.contains(where: { $0.id == web }) { sessions.removeAll { $0.id == web } }
    }

    /// A Code session's window in the Claude app, seen before the session itself was heard of, gets a row
    /// of its own ("desktop-code-…"). Once the session's row knows that window (its `desktopKey`), the
    /// window's row is a second row for the same session: it goes, and a pin on it moves to the session.
    private static func dropWindowTwins(_ list: inout [Session]) {
        let windows = Set(list.compactMap { $0.desktopKey.isEmpty || $0.desktopKey == $0.id ? nil : $0.desktopKey })
        guard list.contains(where: { windows.contains($0.id) }) else { return }
        for twin in list where windows.contains(twin.id) && twin.pinned {
            if let i = list.firstIndex(where: { $0.desktopKey == twin.id && $0.id != twin.id }) { list[i].pinned = true }
        }
        list.removeAll { windows.contains($0.id) }
    }

    /// An editor's window with this title is in front: the session whose tab it shows has been seen.
    func sawEditorWindow(title: String, bundle: String) {
        let here = sessions.filter { $0.isEditorTab && $0.runs(inEditor: bundle) }
        guard let shown = EditorWatcher.session(shownIn: title, among: here), shown.unseen,
              let i = sessions.firstIndex(where: { $0.id == shown.id }) else { return }
        sessions[i].unseen = false
    }

    /// Whether the session the desktop watcher knows by this id still carries its unseen mark.
    func isUnseen(desktopID id: String) -> Bool {
        sessions.contains { $0.unseen && ($0.id == id || $0.desktopKey == id) }
    }

    /// The desktop app copy that showed these sessions quit: nothing in it is running any more.
    func markDone(ids: Set<String>) {
        let now = Date()
        var list = sessions
        for i in list.indices where list[i].status != .done
            && (ids.contains(list[i].id) || ids.contains(list[i].desktopKey)) && !list[i].hooked {
            list[i].status = .done
            list[i].since = now
        }
        let result = sorted(list)
        if result != sessions { sessions = result }
    }

    /// Every 30 seconds: drop desktop sessions past 24 hours, follow what Chrome's tabs show (a Chrome
    /// profile gone quiet shows nothing), settle sessions that stopped reporting, forget old removals and pins.
    private func tidy() {
        followWebOpen() // (a Chrome profile or Chrome itself may have gone quiet)
        let now = Date()
        // Open sessions stay, however old. Chrome says what its tabs show every half minute: when that stops
        // (Chrome quit, the extension gone), its tabs are closed as far as Juggle can tell.
        var list = sessions
        // Desktop app sessions are listed for 24 hours after their last activity (while their copy runs).
        let live = Set(liveSessions(in: HistoryScanner.configDirs()).map(\.id))
        let stale = Set(list.lazy.filter { s in s.kind == .desktop && !s.dataDir.isEmpty && s.status == .done
            && !live.contains(s.id) && now.timeIntervalSince(s.lastUpdate) > Self.window
            && !self.desktopShown.contains(s.id) && (s.desktopKey.isEmpty || !self.desktopShown.contains(s.desktopKey))
        }.map(\.id))
        keepPins(of: list.filter { stale.contains($0.id) })
        list.removeAll { stale.contains($0.id) }
        dropGoneFromApp(&list)

        // A claude.ai tab repeats its status while Claude works. If it goes quiet, the chat isn't working
        // any more as far as we can tell. (A Code session on the web is listed with its state every half
        // minute: it is current for as long as that list keeps coming.)
        for i in list.indices where list[i].kind == .web && list[i].status != .done
            && now.timeIntervalSince(list[i].lastUpdate) > 150
            && now.timeIntervalSince(webCodeHeard[list[i].id] ?? .distantPast) > 150 {
            list[i].status = .done
            list[i].since = list[i].lastUpdate
        }
        // A Claude Code session reports every step. Hours of silence mean it ended without saying so.
        for i in list.indices where list[i].kind != .web && list[i].status == .thinking
            && now.timeIntervalSince(list[i].lastUpdate) > 3 * 3600 {
            list[i].status = .done
            list[i].since = list[i].lastUpdate
        }
        let result = sorted(list)
        if result != sessions { sessions = result }
        savedPins = savedPins.filter { now.timeIntervalSince($0.value) < Self.pinsWait }
        let before = dismissed.count
        dismissed = dismissed.filter { now.timeIntervalSince($0.value) < Self.window }
        if dismissed.count != before { scheduleSave() }
    }

    // MARK: - ChatGPT

    /// The ChatGPT app's chats and Codex sessions: the watcher's list replaces what was listed before.
    private func applyChatGPT(_ items: [ChatGPTWatcher.Item]) {
        let now = Date()
        var list = sessions
        let ids = Set(items.map(\.id))
        let gone = list.filter { $0.id.hasPrefix(ChatGPTWatcher.idPrefix) && !ids.contains($0.id) }
        keepPins(of: gone) // (a pin waits for the chat to come back, as for every other session)
        list.removeAll { $0.id.hasPrefix(ChatGPTWatcher.idPrefix) && !ids.contains($0.id) }
        for item in items {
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
            } else if item.thinking || !(dismissed[item.id].map { $0 >= item.lastActivity } ?? false) {
                let since = item.thinking ? now : item.lastActivity
                var s = Session(id: item.id, title: title, cwd: "", appBundle: ChatGPTWatcher.bundleID,
                                termProgram: "", status: status, since: since, lastUpdate: since)
                s.titleSource = .claude
                s.url = item.url
                s.sourceOverride = item.source
                s.pinned = takePin(item.id)
                list.append(s)
            }
        }
        let result = sorted(list)
        if result != sessions { sessions = result }
    }

    /// Opens a chat in the ChatGPT app. Its chatgpt.com links go to the right chat but leave the window where it
    /// is, so codex://launch, which only brings the window forward, goes first.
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

    // MARK: - Remembering the list between restarts

    private struct Saved: Codable {
        var sessions: [Session]
        var dismissed: [String: Date]
        /// Pinned sessions, open or not (a pin waits for its session to open again). Optional for older lists.
        var pins: [String]?
        /// When each pin of a closed session started waiting. Optional for older lists.
        var pinsWaiting: [String: Date]?

        init(sessions: [Session], dismissed: [String: Date], pins: [String], pinsWaiting: [String: Date]) {
            self.sessions = sessions
            self.dismissed = dismissed
            self.pins = pins
            self.pinsWaiting = pinsWaiting
        }

        /// One session this build cannot read (written by a newer one, say) costs that session, not
        /// the whole list with its pins and removals.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            sessions = try container.decode([Lenient].self, forKey: .sessions).compactMap(\.session)
            dismissed = (try? container.decode([String: Date].self, forKey: .dismissed)) ?? [:]
            pins = try? container.decode([String].self, forKey: .pins)
            pinsWaiting = try? container.decode([String: Date].self, forKey: .pinsWaiting)
        }

        private struct Lenient: Decodable {
            let session: Session?
            init(from decoder: Decoder) throws { session = try? Session(from: decoder) }
        }
    }

    private static var stateURL: URL {
        Config.dataFolder.appendingPathComponent("state.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.stateURL) else { return }
        guard let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
            // Not readable at all: set it aside instead of saving a fresh list over it.
            let aside = Self.stateURL.deletingLastPathComponent().appendingPathComponent("state.bad.json")
            _ = try? FileManager.default.replaceItemAt(aside, withItemAt: Self.stateURL)
            return
        }
        let now = Date()
        dismissed = saved.dismissed.filter { now.timeIntervalSince($0.value) < Self.window }
        // Only what is open now is listed. A Claude Code process that still runs is known at once; a window of
        // the desktop app or a Chrome tab says so in a moment, and its session comes back then.
        for id in (saved.pins ?? []) + saved.sessions.filter(\.pinned).map(\.id) {
            let key = Self.pinKey(id)
            let since = saved.pinsWaiting?[key] ?? now
            if now.timeIntervalSince(since) < Self.pinsWait { savedPins[key] = since }
        }
        let live = Set(liveSessions(in: HistoryScanner.configDirs()).map(\.id))
        running = live
        let copies = runningDesktopFolders()
        // Folders are known by their real path (a list saved before that may name a link): first, so the
        // test below compares like with like.
        var all = saved.sessions
        for i in all.indices {
            if !all[i].dataDir.isEmpty { all[i].dataDir = Profiles.real(all[i].dataDir) }
            if !all[i].configDir.isEmpty { all[i].configDir = Profiles.real(all[i].configDir) }
        }
        var list = all.filter {
            !$0.id.hasPrefix("chrome-") && (live.contains($0.id)
                || inRunningCopy($0, copies) && now.timeIntervalSince($0.lastUpdate) < Self.window)
        }
        for s in list where s.pinned { savedPins[Self.pinKey(s.id)] = nil }
        // We can't know what kept running while Juggle was closed; a running session says so with its next step.
        for i in list.indices where list[i].status == .thinking {
            wereThinking.insert(list[i].id)
            list[i].status = .done
            list[i].since = list[i].lastUpdate
        }
        sessions = sorted(list)
    }

    private func scheduleSave() {
        guard saveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Writes the list to disk at once. (Changes are otherwise gathered for a second; on quitting there
    /// is no second.)
    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        let pins = Set(savedPins.keys).union(sessions.filter(\.pinned).map { Self.pinKey($0.id) })
        let saved = Saved(sessions: sessions, dismissed: dismissed, pins: pins.sorted(), pinsWaiting: savedPins)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        let url = Self.stateURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - Jumping to a session

    /// Bring the session's window to the front, or open it again if it was closed.
    func jump(to s: Session) {
        // Going to a session is what "seeing" it means.
        if let i = sessions.firstIndex(where: { $0.id == s.id }), sessions[i].unseen {
            var list = sessions
            list[i].unseen = false
            sessions = list
        }
        if s.id.hasPrefix(ChatGPTWatcher.idPrefix) {
            openChatGPT(s.url)
            return
        }
        if s.url.hasPrefix("claude://") {
            // In the Claude desktop app: bring forward the window showing it (right copy of the app, right
            // account); if that window moved on and there's a single copy, its link reopens it.
            let key = s.desktopKey.isEmpty ? s.id : s.desktopKey
            if desktopWatcher?.focus(sessionID: key) == true { return }
            // The window moved on: open it again in the copy that showed it (copies can share a data folder).
            openDesktopLink(s.url, dataDir: s.dataDir, copy: desktopWatcher?.copy(showing: key))
            return
        }
        if s.kind == .web {
            if !s.url.isEmpty, focusChromeTab(url: s.url) { return }
            // No claude.ai tab is open: open it in a new one.
            run("/usr/bin/open", ["-b", "com.google.Chrome"] + (s.url.isEmpty ? [] : [s.url]))
            return
        }
        if s.kind == .desktop {
            openDesktopApp(dataDir: s.dataDir)
            return
        }
        if s.isEditor, !s.cwd.isEmpty {
            // Opening the project folder focuses the existing editor window for it.
            run("/usr/bin/open", ["-b", editorBundle(for: s), s.cwd])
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
        // A terminal session. If it's still open, bring its terminal forward.
        let pid = livePID(of: s)
        if let pid, let app = owningApp(of: pid) {
            remember(terminal: app.bundleIdentifier)
            // Its own tab, where the terminal lets us pick one; else the terminal as it is.
            if !focusTerminalTab(of: pid, in: app) { app.activate(options: [.activateAllWindows]) }
            return
        }
        // Running, but under no app we can find from its process (inside tmux or screen, say): the
        // terminal it was started from, as it is.
        if !s.appBundle.isEmpty, pid != nil || s.status != .done,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: s.appBundle).first {
            app.activate(options: [.activateAllWindows])
            return
        }
        if pid != nil { return } // still running: never start a second one beside it
        resumeInTerminal(s)
    }

    private func editorBundle(for s: Session) -> String {
        if !s.appBundle.isEmpty { return s.appBundle }
        let cursor = "com.todesktop.230313mzl4w4u92", vscode = "com.microsoft.VSCode"
        let cursorRuns = !NSRunningApplication.runningApplications(withBundleIdentifier: cursor).isEmpty
        let vscodeRuns = !NSRunningApplication.runningApplications(withBundleIdentifier: vscode).isEmpty
        return vscodeRuns && !cursorRuns ? vscode : cursor
    }

    /// Brings forward the copy of the Claude desktop app that uses this data folder, or starts it.
    private func openDesktopApp(dataDir: String) {
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: DesktopWatcher.bundleID)
        let folder = Profiles.real(dataDir)
        // Folders are compared by real path: a copy started on a link to this folder uses it too.
        if let app = copies.first(where: { DesktopWatcher.dataDir(ofPID: $0.processIdentifier) == folder })
            ?? (dataDir.isEmpty ? copies.first : nil) {
            app.activate(options: [.activateAllWindows])
            return
        }
        // No copy uses it: start one on it. (A plain `open` would bring forward whichever copy runs.)
        if dataDir.isEmpty, copies.isEmpty {
            run("/usr/bin/open", ["-b", DesktopWatcher.bundleID])
        } else if dataDir.isEmpty || folder == Profiles.defaultDesktop {
            run("/usr/bin/open", ["-n", "-b", DesktopWatcher.bundleID])
        } else {
            let path = Profiles.shared.launchPath(ofDesktop: folder)
            run("/usr/bin/open", ["-n", "-b", DesktopWatcher.bundleID, "--args", "--user-data-dir=\(path)"])
        }
    }

    /// Opens a claude:// link in the copy of the desktop app that uses this data folder.
    private func openDesktopLink(_ link: String, dataDir: String, copy: pid_t? = nil) {
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: DesktopWatcher.bundleID)
        let target = copies.first { $0.processIdentifier == copy }
            ?? copies.first { DesktopWatcher.dataDir(ofPID: $0.processIdentifier) == Profiles.real(dataDir) }
        if !dataDir.isEmpty, target == nil, !(copies.isEmpty && Profiles.real(dataDir) == Profiles.defaultDesktop) {
            // The session's copy of the app isn't running (and a link would go to another copy): start it.
            openDesktopApp(dataDir: dataDir)
            return
        }
        if copies.count > 1, let target {
            // macOS hands a link to any one of the running copies, so give it to the right one directly.
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL),
                targetDescriptor: NSAppleEventDescriptor(processIdentifier: target.processIdentifier),
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
            )
            event.setParam(NSAppleEventDescriptor(string: link), forKeyword: keyDirectObject)
            if (try? event.sendEvent(options: [.noReply], timeout: 2)) != nil {
                target.activate(options: [.activateAllWindows])
                return
            }
        }
        run("/usr/bin/open", [link])
    }

    /// Claude Code keeps one small file per running session (<config folder>/sessions/<pid>.json).
    private func liveSessions(in dirs: [String]) -> [(id: String, pid: pid_t)] {
        var found: [(id: String, pid: pid_t)] = []
        for dir in dirs {
            let folder = URL(fileURLWithPath: dir).appendingPathComponent("sessions")
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let id = json["sessionId"] as? String,
                      let pid = (json["pid"] as? NSNumber)?.int32Value,
                      Profiles.runsSession(json) else { continue }
                found.append((id, pid))
            }
        }
        return found
    }

    private func livePID(of s: Session) -> pid_t? {
        let dirs = s.configDir.isEmpty ? HistoryScanner.configDirs() : [s.configDir]
        return liveSessions(in: dirs).first { $0.id == s.id }?.pid
    }

    private func remember(terminal bundle: String?) {
        guard let bundle, Self.scriptTerminals.contains(bundle) else { return }
        if UserDefaults.standard.string(forKey: "lastTerminal") != bundle {
            UserDefaults.standard.set(bundle, forKey: "lastTerminal")
        }
    }

    /// The terminal the user works in: where this session ran, else where a Claude Code session runs
    /// right now, else the one used last. Nil when unknown (macOS then picks, which means Terminal).
    private func terminalBundle(for s: Session) -> String? {
        if Self.scriptTerminals.contains(s.appBundle) { return s.appBundle }
        for live in liveSessions(in: HistoryScanner.configDirs()) {
            if let bundle = owningApp(of: live.pid)?.bundleIdentifier, Self.scriptTerminals.contains(bundle) {
                remember(terminal: bundle)
                return bundle
            }
        }
        return UserDefaults.standard.string(forKey: "lastTerminal")
    }

    /// The Claude Code program itself. A shell alias or function named `claude` can be something else.
    private static func claudeBinary() -> String? {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// The terminal device a process is attached to, e.g. "/dev/ttys012".
    private func terminalDevice(of pid: pid_t) -> String? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0,
              let name = devname(info.kp_eproc.e_tdev, S_IFCHR) else { return nil }
        let device = String(cString: name)
        return device.hasPrefix("tty") ? "/dev/\(device)" : nil
    }

    /// Selects the tab (and window) of iTerm or Terminal in which this process runs, found by its terminal
    /// device. The first time, macOS asks to let Juggle control that terminal.
    private func focusTerminalTab(of pid: pid_t, in app: NSRunningApplication) -> Bool {
        guard let tty = terminalDevice(of: pid),
              tty.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "/") }) else { return false }
        let script: String
        switch app.bundleIdentifier {
        case "com.googlecode.iterm2":
            script = """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if (tty of s) is "\(tty)" then
                                select w
                                tell t to select
                                tell s to select
                                activate
                                return "ok"
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return "missing"
            """
        case "com.apple.Terminal":
            script = """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if (tty of t) is "\(tty)" then
                            set selected tab of w to t
                            set index of w to 1
                            activate
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            return "missing"
            """
        default:
            return false
        }
        return runScript(script, what: "terminal tab lookup") == "ok"
    }

    /// The app whose window the process runs in: the first regular app among its parents.
    private func owningApp(of pid: pid_t) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<12 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular {
                return app
            }
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, current]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
            let parent = info.kp_eproc.e_ppid
            if parent <= 1 { return nil }
            current = parent
        }
        return nil
    }

    /// A terminal session that was closed: continue it in a new window or tab of the user's terminal,
    /// under the account (config folder) it belongs to.
    private func resumeInTerminal(_ s: Session) {
        // Only ids that look like Claude Code's are put on a command line.
        guard s.kind == .code, !s.id.isEmpty,
              s.id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return }
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var lines = ["#!/bin/zsh"]
        if !s.cwd.isEmpty { lines.append("cd \(quoted(s.cwd)) 2>/dev/null") }
        // The account is chosen by the config folder; the default folder means the variable is not set.
        let account = !s.configDir.isEmpty && Profiles.real(s.configDir) != Profiles.defaultCLI
            ? "export CLAUDE_CONFIG_DIR=\(quoted(s.configDir))" : "unset CLAUDE_CONFIG_DIR"
        // The program by its path where we can find it; else `command claude`, which skips aliases and
        // functions. Run through a login zsh, so it has the PATH and settings of their terminal.
        let program = Self.claudeBinary().map(quoted) ?? "command claude"
        lines.append("exec /bin/zsh -lic \(quoted("\(account); exec \(program) --resume \(s.id)"))")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("juggle-resume-\(s.id).command")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            if let terminal = terminalBundle(for: s),
               NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminal) != nil {
                run("/usr/bin/open", ["-b", terminal, file.path])
            } else {
                run("/usr/bin/open", [file.path])
            }
        } catch {
            NSLog("Juggle: could not prepare the resume command: \(error)")
        }
    }

    /// Brings forward the Chrome tab that shows `url`. Without one, a claude.ai tab goes there (one in the
    /// same part of claude.ai first, then any; windows in front first), rather than a new tab every time.
    /// False when Chrome has no claude.ai tab at all.
    ///
    /// Each running copy of Chrome is asked by its process. Asked by name, a second copy started with a
    /// profile folder of its own (as some tools start one) answers for all of them, with no windows.
    private func focusChromeTab(url: String) -> Bool {
        struct Place { let chrome: SBApplication; let window: SBObject; let tabs: SBElementArray; let urls: [String] }
        var places: [Place] = []
        for copy in NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome") {
            guard let chrome = SBApplication(processIdentifier: copy.processIdentifier) else { continue }
            chrome.timeout = 180 // ticks: 3 seconds (this runs on the main thread)
            for case let window as SBObject in (chrome.value(forKey: "windows") as? SBElementArray) ?? SBElementArray() {
                guard let tabs = window.value(forKey: "tabs") as? SBElementArray,
                      let urls = tabs.value(forKey: "URL") as? [String] else { continue }
                places.append(Place(chrome: chrome, window: window, tabs: tabs, urls: urls))
            }
        }
        func show(_ place: Place, tab i: Int, goTo: String?) {
            if let goTo, let tab = place.tabs.object(at: i) as? SBObject { tab.setValue(goTo, forKey: "URL") }
            place.window.setValue(i + 1, forKey: "activeTabIndex")
            place.window.setValue(1, forKey: "index")
            place.chrome.activate()
        }
        for place in places {
            if let i = place.urls.firstIndex(where: { $0.hasPrefix(url) }) {
                show(place, tab: i, goTo: nil)
                return true
            }
        }
        let area = url.hasPrefix("https://claude.ai/code/") ? "https://claude.ai/code" : "https://claude.ai/chat"
        for wanted in [area, "https://claude.ai/"] {
            for place in places {
                if let i = place.urls.firstIndex(where: { $0.hasPrefix(wanted) }) {
                    show(place, tab: i, goTo: url)
                    return true
                }
            }
        }
        return false
    }

    /// Runs an AppleScript and gives what it returned. It runs on the main thread, so an app that does
    /// not answer is given a few seconds, not AppleScript's two minutes.
    private func runScript(_ source: String, what: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: "with timeout of 3 seconds\n\(source)\nend timeout")?.executeAndReturnError(&error)
        if let error { NSLog("Juggle: \(what) failed: \(error)") }
        return result?.stringValue
    }

    private func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
    }
}

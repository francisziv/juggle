import Foundation

/// One Claude Code session's tool calls that have not finished, for its live line: what it is doing,
/// and, when it stops for your permission, which call it asks about. Each call's words are made the
/// moment it starts (`LiveWording`); its input is not kept.
struct ToolTracker {
    struct Pending: Equatable {
        let tool: String
        /// Tells two calls with the same input apart from others (not the input itself).
        let fingerprint: Int
        let ask: LiveText
        let activity: LiveText?
        let at: Date
        /// A subagent's call: it may ask, but it doesn't change what the main agent is said to do.
        let subagent: Bool
        /// Which subagent made it (its `agent_id`), when one did.
        var agent: String?
        /// It waits for a person by its nature (a question, a plan to approve).
        var asksAlways: Bool { tool == "AskUserQuestion" || tool == "ExitPlanMode" }
    }

    /// How long a call or a PermissionRequest is taken to be what a permission prompt is about.
    static let askWindow: TimeInterval = 30

    private(set) var pending: [String: Pending] = [:]
    private var order: [String] = []
    private var permission: (tool: String, fingerprint: Int, ask: LiveText, at: Date)?
    /// The call the session's ask is about, when known.
    private(set) var asked: String?

    /// A call started (PreToolUse). Returns what the main agent is now doing; nil: keep what shows.
    mutating func started(id: String?, tool: String, input: ToolInput?, subagent: Bool, agent: String? = nil,
                          at now: Date) -> LiveText? {
        let key = id ?? "\(tool)-\(now.timeIntervalSince1970)"
        let alike = pending.values.filter { $0.tool == tool && !$0.subagent }.count + 1
        let activity = subagent ? nil : LiveWording.activity(tool: tool, input: input, alike: alike)
        if pending[key] == nil { order.append(key) }
        pending[key] = Pending(tool: tool, fingerprint: input?.hashValue ?? 0, ask: LiveWording.ask(tool: tool, input: input),
                               activity: activity, at: now, subagent: subagent, agent: subagent ? agent : nil)
        if order.count > 64 { forget(order[0]) } // (calls whose end was never heard)
        return activity
    }

    /// A call ended (PostToolUse, PostToolUseFailure). True when the main agent has nothing left running.
    @discardableResult mutating func finished(id: String?) -> Bool {
        if let id { forget(id) }
        return !pending.values.contains { !$0.subagent }
    }

    private mutating func forget(_ id: String) {
        pending[id] = nil
        order.removeAll { $0 == id }
        if asked == id { asked = nil }
    }

    /// The tools that run a subagent.
    static let agentTools: Set<String> = ["Task", "Agent"]

    /// Whether a call that starts or ends (`starting`; made by subagent `agent`, if one) should leave the "needs
    /// you" state: not when the ask is about another call that still waits (a parallel call finishing says
    /// nothing about it). When the call that waits is a subagent's, that same subagent starting another call
    /// means it was answered, and so does a call that runs a subagent ending: its subagents are done.
    func endsAsk(_ id: String?, starting: Bool = false, agent: String? = nil) -> Bool {
        guard let asked, let waiting = pending[asked], let id else { return true }
        if id == asked { return true }
        guard let owner = waiting.agent else { return false }
        if starting { return agent == owner }
        guard let call = pending[id] else { return false }
        return !call.subagent && Self.agentTools.contains(call.tool)
    }

    /// A call that asks the user by its nature: the ask is about it.
    mutating func asking(_ id: String?) { asked = id }

    /// Claude Code's PermissionRequest: the exact call it is about to ask for (the prompt itself comes
    /// with the Notification, which switches the status).
    mutating func permissionRequested(tool: String, input: ToolInput?, at now: Date) {
        permission = (tool, input?.hashValue ?? 0, LiveWording.ask(tool: tool, input: input), now)
    }

    /// What a permission prompt asks: the PermissionRequest just before it; else the newest unanswered call
    /// (of the tool its message names, if it names one); else the message's own words; else
    /// "Waiting for your approval". Remembers which call it is about.
    mutating func askForPrompt(message: String?, at now: Date) -> LiveText {
        if let asked, let p = pending[asked], p.asksAlways { return p.ask }
        let named = LiveWording.tool(inMessage: message)
        if let perm = permission, now.timeIntervalSince(perm.at) <= Self.askWindow, named == nil || named == perm.tool {
            asked = order.last { pending[$0]?.tool == perm.tool && pending[$0]?.fingerprint == perm.fingerprint }
            return perm.ask
        }
        let recent = order.reversed().filter { id in
            guard let p = pending[id] else { return false }
            return now.timeIntervalSince(p.at) <= Self.askWindow && !p.asksAlways
        }
        if let id = recent.first(where: { named == nil || pending[$0]?.tool == named }), let p = pending[id] {
            asked = id
            return p.ask
        }
        asked = nil
        return LiveWording.ask(fromMessage: message) ?? .asking("Waiting for your approval")
    }

    /// The turn is over (or a new one began): nothing is pending any more.
    mutating func reset() { self = ToolTracker() }
}

/// What the store keeps for live lines, besides the lines themselves (`Session.live`): each session's
/// pending calls, when its line last changed, the change waiting its turn, and Codex's approvals.
/// In memory only.
final class LiveBook {
    /// A phrase stays at least this long; a newer one waits, and only the newest waiting one is kept.
    static let dwell: TimeInterval = 1.5
    /// With no call left running for this long, the line goes back to plain "Working".
    static let calm: TimeInterval = 10

    var tools: [String: ToolTracker] = [:]
    var shownAt: [String: Date] = [:]
    var dwellWork: [String: DispatchWorkItem] = [:]
    var calmWork: [String: DispatchWorkItem] = [:]
    /// Codex: the approvals its PermissionRequest hook announced, by row id, and the watcher's last list
    /// (judged again when a request's moment comes, as the files may not change while Codex waits).
    var codexRequests: [String: CodexRequest] = [:]
    var codexItems: [ChatGPTWatcher.Item] = []
    var codexCheck: DispatchWorkItem?

    /// How long a new phrase waits before it may show, given when the line last changed.
    static func wait(shownAt: Date?, now: Date) -> TimeInterval {
        guard let shownAt else { return 0 }
        return max(0, dwell - now.timeIntervalSince(shownAt))
    }

    /// Forgets everything about a session's live line (its turn ended, or it left).
    func reset(_ id: String) {
        tools[id] = nil
        shownAt[id] = nil
        dwellWork.removeValue(forKey: id)?.cancel()
        calmWork.removeValue(forKey: id)?.cancel()
    }
}

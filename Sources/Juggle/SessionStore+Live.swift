import AppKit

extension SessionStore {
    // MARK: - Live lines: what a session asks or does right now

    /// Shows a live text on a session's row. Only that row changes: the list is not sorted again, not
    /// saved, and nothing is announced.
    func setLive(_ id: String, _ live: LiveText?) {
        guard let i = sessions.firstIndex(where: { $0.id == id }), sessions[i].live != live else { return }
        var list = sessions
        list[i].live = live
        liveOnly = true
        sessions = list
        liveOnly = false
    }

    /// Shows what a working session does, calmly: a phrase stays at least `LiveBook.dwell`, a newer one
    /// waits its turn (only the newest waiting one is kept), and nothing shows unless the session works.
    func showActivity(_ id: String, _ live: LiveText?, now: Date = Date()) {
        liveBook.dwellWork.removeValue(forKey: id)?.cancel()
        let apply = { [weak self] in
            guard let self else { return }
            self.liveBook.dwellWork[id] = nil
            guard let s = self.sessions.first(where: { $0.id == id }), s.status == .thinking, s.live != live else { return }
            self.setLive(id, live)
            self.liveBook.shownAt[id] = Date()
        }
        let wait = LiveBook.wait(shownAt: liveBook.shownAt[id], now: now)
        if wait <= 0 { apply(); return }
        let work = DispatchWorkItem(block: apply)
        liveBook.dwellWork[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    /// Forgets a session's live line and the calls behind it: its turn ended, or a new one began.
    func clearLive(_ id: String) {
        liveBook.reset(id)
        setLive(id, nil)
    }

    /// A Claude Code tool call started or ended: the session's activity, and what a prompt would be about.
    /// (Its own light path: the status and the saved list go their usual way, at most once a minute.)
    func noteTool(_ event: String, _ p: HookPayload, id: String, now: Date) {
        var tracker = liveBook.tools[id] ?? ToolTracker()
        let subagent = p.agentId?.isEmpty == false
        if event == "PreToolUse" {
            let activity = tracker.started(id: p.toolUseId, tool: p.toolName ?? "", input: p.toolInput, subagent: subagent,
                                           agent: p.agentId, at: now)
            liveBook.tools[id] = tracker
            guard !subagent else { return } // (a sign of life, not what the session is said to do)
            liveBook.calmWork.removeValue(forKey: id)?.cancel()
            if let activity { showActivity(id, activity, now: now) }
        } else {
            let idle = tracker.finished(id: p.toolUseId)
            liveBook.tools[id] = tracker
            guard idle, !subagent else { return }
            // Nothing new for a while once the last call is done: back to plain "Working".
            liveBook.calmWork.removeValue(forKey: id)?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.liveBook.calmWork[id] = nil
                self?.showActivity(id, nil)
            }
            liveBook.calmWork[id] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + LiveBook.calm, execute: work)
        }
    }

    /// The ask a Notification brings, by its kind. Nil for a notification that asks nothing.
    func ask(for p: HookPayload, id: String, now: Date) -> LiveText? {
        switch p.notificationType {
        case "elicitation_dialog"?:
            return LiveWording.elicitation(server: p.mcpServerName, message: p.message, url: false)
        case "elicitation_url_dialog"?:
            return LiveWording.elicitation(server: p.mcpServerName, message: nil, url: true)
        case "agent_needs_input"?:
            return .asking("Waiting for your input")
        default:
            var tracker = liveBook.tools[id] ?? ToolTracker()
            let ask = tracker.askForPrompt(message: p.message, at: now)
            liveBook.tools[id] = tracker
            return ask
        }
    }
}

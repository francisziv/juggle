import Foundation

extension SessionStore {
    // MARK: - Codex approvals

    /// An event from Codex's own hook (`sessions-hook.sh codex`, see scripts/add_hooks.py). Codex sessions
    /// are listed from Codex's files (`ChatGPTWatcher`); the hook only says when Codex is about to ask for
    /// an approval, which those files never say.
    func handleCodex(_ p: HookPayload, event: String, now: Date) {
        guard let thread = Self.codexThread(p) else { return }
        let id = ChatGPTWatcher.idPrefix + thread
        switch event {
        case "PermissionRequest":
            // Another PermissionRequest hook may answer it itself, with no one asked: then it can't be told whether
            // you were, and a false "Needs you" is worse than none.
            guard !HookInstaller(home: Config.home).codexHasOtherPermissionHooks() else { return }
            let ask = CodexWording.ask(tool: p.toolName ?? "", input: p.toolInput)
            liveBook.codexRequests[id] = CodexRequest(at: now, ask: ask, callId: p.toolUseId)
            judgeCodexSoon(after: CodexApproval.delay + 0.3)
        case "PostToolUse":
            // The call ran: it was allowed (only that call's end, when the hook says which call).
            guard let r = liveBook.codexRequests[id], r.callId == nil || p.toolUseId == nil || r.callId == p.toolUseId else { return }
            liveBook.codexRequests[id] = nil
            applyChatGPT(liveBook.codexItems)
        default:
            break
        }
    }

    /// The Codex thread a hook event is about: its session file's id (the end of its name), else its session id.
    static func codexThread(_ p: HookPayload) -> String? {
        if let path = p.transcriptPath, path.hasSuffix(".jsonl") {
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            let id = String(name.suffix(36))
            if UUID(uuidString: id) != nil { return id.lowercased() }
        }
        guard let id = p.sessionId, !id.isEmpty, id.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }
        return id.lowercased()
    }

    /// Judges the Codex requests again in a moment, with the watcher's last list (Codex writes nothing
    /// while it waits, so no file change would bring it).
    func judgeCodexSoon(after delay: TimeInterval) {
        liveBook.codexCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.liveBook.codexCheck = nil
            self.applyChatGPT(self.liveBook.codexItems)
        }
        liveBook.codexCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// What a Codex session waits for you to answer, if anything: a question it asked, or an approval its
    /// hook announced that has gone unanswered (see `CodexApproval`).
    func codexAsk(_ item: ChatGPTWatcher.Item, now: Date) -> LiveText? {
        let turn = CodexApproval.alive(item.turn, thinking: item.thinking)
        if turn?.running == true, turn?.asking == true {
            return LiveText(kind: .question, lead: "Codex has a question", gist: "Has a question")
        }
        guard var request = liveBook.codexRequests[item.id] else { return nil }
        switch CodexApproval.judge(&request, turn: turn, now: now) {
        case .waiting:
            liveBook.codexRequests[item.id] = request
            return request.ask
        case .notYet:
            liveBook.codexRequests[item.id] = request
            if liveBook.codexCheck == nil { judgeCodexSoon(after: 2) }
            return nil
        case .over:
            liveBook.codexRequests[item.id] = nil
            return nil
        }
    }

    /// Requests about sessions the watcher doesn't list are let go after a minute.
    func forgetStrayCodexRequests(listed: Set<String>, now: Date) {
        liveBook.codexRequests = liveBook.codexRequests.filter { listed.contains($0.key) || now.timeIntervalSince($0.value.at) < 60 }
    }
}

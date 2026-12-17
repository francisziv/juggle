import AppKit

extension SessionStore {
    // MARK: - ChatGPT

    /// The ChatGPT app's chats and Codex sessions: the watcher's list replaces what was listed before.
    func applyChatGPT(_ items: [ChatGPTWatcher.Item]) {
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
    func openChatGPT(_ url: String) {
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
}

import AppKit
import ApplicationServices

/// Lists the agents of Alta's Done app through macOS Accessibility (the same switch as the Claude desktop app).
/// Done keeps everything on its server, but its side list shows every agent with its status, so that is what is
/// read here: "<name>. <status, or the last message>". Done's own chat has no status in that list; whether it works
/// is only known while that chat is open.
final class DoneWatcher {
    static let bundleID = "com.altahq.done.desktop"
    static let idPrefix = "done-"
    private static let mainID = idPrefix + "main"

    struct Item {
        let id: String
        let title: String
        let status: SessionStatus // .done: not working now
    }

    /// One button of the window, in page order.
    struct Button {
        let label: String
        let element: AXUIElement?
    }

    private struct Page {
        var path = ""
        var buttons: [Button] = []
        var openChatWorking = false
    }

    private let onChange: ([Item]) -> Void
    private let queue = DispatchQueue(label: "done-watcher", qos: .utility)
    private var timer: Timer?
    private var busy = false
    private var prepared: pid_t = 0
    private var agents: [Item] = [] // the last list seen: it stays when the window or its side list is hidden
    private var mainWorking: Date? // when Done's own chat was last seen working
    private var rows: [String: AXUIElement] = [:]
    private var lastLog = ""

    init(onChange: @escaping ([Item]) -> Void) { self.onChange = onChange }

    func setEnabled(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        if on {
            timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.scan() }
        } else {
            clear()
        }
    }

    /// Opens the agent's chat, as a click on it in Done would, and brings Done forward.
    func focus(sessionID: String) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first,
              let url = app.bundleURL else { return }
        if let row = rows[sessionID] { AXUIElementPerformAction(row, kAXPressAction as CFString) }
        app.activate(options: [.activateAllWindows])
        // Done hides its window when it is closed; opening the app again brings it back.
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func clear() {
        agents = []
        rows = [:]
        mainWorking = nil
        onChange([])
    }

    private func scan() {
        guard !busy, AXIsProcessTrusted() else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first else {
            if !agents.isEmpty || mainWorking != nil { clear() }
            return
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        if prepared != app.processIdentifier {
            prepared = app.processIdentifier
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let pages = ((self.values(root, [kAXWindowsAttribute])[0]) as? [AXUIElement] ?? []).map(self.read)
            DispatchQueue.main.async {
                self.busy = false
                if self.timer != nil { self.update(pages) }
            }
        }
    }

    private func update(_ pages: [Page]) {
        for page in pages {
            if let list = Self.agents(in: page.buttons) {
                agents = list.map(\.item)
                rows = [:]
                for row in list { rows[row.item.id] = row.element }
                if let main = page.buttons.last(where: { DoneLabels.openDone.contains($0.label) }) {
                    rows[Self.mainID] = main.element
                }
            }
            if page.path == "/bee/done" || page.path.hasPrefix("/bee/done/") {
                mainWorking = page.openChatWorking ? Date() : nil
            }
        }
        // Left while it worked: its end can't be seen, so stop claiming it works after 10 minutes.
        if let seen = mainWorking, Date().timeIntervalSince(seen) > 600 { mainWorking = nil }

        // Only numbers, to check that the window is readable.
        let log = "Done: \(pages.count) windows, \(pages.map(\.buttons.count)) buttons, \(agents.count) agents, "
            + "\(agents.filter { $0.status == .thinking }.count) working, \(agents.filter { $0.status == .waiting }.count) waiting"
        if log != lastLog { lastLog = log; NSLog("%@", log) }

        guard !agents.isEmpty || mainWorking != nil || pages.contains(where: { !$0.buttons.isEmpty }) else { return }
        onChange([Item(id: Self.mainID, title: "Done", status: mainWorking != nil ? .thinking : .done)] + agents)
    }

    /// The agents are the buttons between "Open your chat with Done" and "New bee". nil: no list in this window.
    static func agents(in buttons: [Button]) -> [(item: Item, element: AXUIElement?)]? {
        guard let end = buttons.firstIndex(where: { DoneLabels.newAgent.contains($0.label) }),
              let start = buttons[..<end].lastIndex(where: { DoneLabels.openDone.contains($0.label) || $0.label == "Done" })
        else { return nil }
        var seen: [String: Int] = [:]
        return buttons[(start + 1)..<end].compactMap { button in
            guard !button.label.isEmpty else { return nil }
            // When the side list is narrow it has names only, and no status.
            let dot = button.label.range(of: ". ")
            let name = dot.map { String(button.label[..<$0.lowerBound]) } ?? button.label
            let text = dot.map { String(button.label[$0.upperBound...]) } ?? ""
            let n = (seen[name] ?? 0) + 1
            seen[name] = n
            return (Item(id: idPrefix + "agent-" + name + (n > 1 ? "#\(n)" : ""), title: name, status: status(text)), button.element)
        }
    }

    static func status(_ text: String) -> SessionStatus {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // "Working on 3 things" → "Working on {{count}} things"
        let general = text.replacingOccurrences(of: #"\p{Nd}+"#, with: "{{count}}", options: .regularExpression)
        if DoneLabels.working.contains(text) || DoneLabels.working.contains(general) { return .thinking }
        return DoneLabels.waiting.contains(text) ? .waiting : .done
    }

    // MARK: - Reading the window

    private func read(_ window: AXUIElement) -> Page {
        var page = Page()
        var visited = 0
        func walk(_ el: AXUIElement, _ depth: Int) {
            if visited > 6000 || depth > 60 { return }
            visited += 1
            let v = values(el, [kAXRoleAttribute, kAXDescriptionAttribute, kAXTitleAttribute, kAXChildrenAttribute, "AXURL"])
            let role = v[0] as? String
            let label = [v[1] as? String, v[2] as? String].compactMap { $0 }.first { !$0.isEmpty } ?? ""
            if role == "AXWebArea", page.path.isEmpty { page.path = (v[4] as? URL)?.path ?? "" }
            if DoneLabels.openChatWorking.contains(label) { page.openChatWorking = true }
            if role == kAXButtonRole { page.buttons.append(Button(label: label, element: el)) }
            for c in v[3] as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        walk(window, 0)
        return page
    }

    /// Several attributes in one call; what is missing comes back as something else than the expected type.
    private func values(_ el: AXUIElement, _ names: [String]) -> [AnyObject?] {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(el, names as CFArray, [], &out) == .success,
              let list = out as [AnyObject]?, list.count == names.count else { return names.map { _ in nil } }
        return list
    }
}

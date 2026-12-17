import AppKit
import ApplicationServices

/// Notices that the user is looking at a Claude tab in VS Code or Cursor, so its session no longer counts
/// as unseen. The title of an editor's window starts with the name of the tab open in it ("<tab> — <folder>"),
/// and a Claude tab is named after its session: only that title is read, through macOS Accessibility (the same
/// switch as the Claude desktop app), and only while a session in an editor is marked unseen.
final class EditorWatcher {
    private weak var store: SessionStore?
    private let queue = DispatchQueue(label: "Juggle.EditorWatcher", qos: .utility)
    private var timer: Timer?
    private var busy = false

    init(store: SessionStore) { self.store = store }

    func setEnabled(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
        timer.tolerance = 0.3
        self.timer = timer
    }

    private func look() {
        guard !busy, let store, store.sessions.contains(where: { $0.unseen && $0.isEditorTab }),
              let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier,
              store.sessions.contains(where: { $0.unseen && $0.isEditorTab && $0.runs(inEditor: bundle) }),
              AXIsProcessTrusted() else { return }
        busy = true
        let pid = app.processIdentifier
        queue.async { [weak self] in
            let title = Self.focusedWindowTitle(of: pid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                // (Still in front: the user may have gone elsewhere while the title was being read.)
                guard self.timer != nil, let title,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                self.store?.sawEditorWindow(title: title, bundle: bundle)
            }
        }
    }

    private static func focusedWindowTitle(of pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        // (A CF type, checked by its type id above.) swiftlint:disable:next force_cast
        let element = window as! AXUIElement
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }

    // MARK: - Which session a window shows

    private static let separator = " — "

    /// The one session whose tab this window title names. nil when none does, or when several could:
    /// a dot that stays is better than one that goes out on an answer nobody read.
    static func session(shownIn windowTitle: String, among sessions: [Session]) -> Session? {
        let window = plain(windowTitle)
        let matches = sessions.filter { names(window, $0.title) }
        if matches.count < 2 { return matches.first }
        let here = matches.filter { !$0.project.isEmpty && window.components(separatedBy: separator).dropFirst().contains(plain($0.project)) }
        return here.count == 1 ? here.first : nil
    }

    /// Whether the window's title starts with this session's tab. A long name is cut in the tab:
    /// its first 24 characters, then "…".
    private static func names(_ window: String, _ sessionTitle: String) -> Bool {
        let title = plain(sessionTitle)
        guard !title.isEmpty else { return false }
        if window == title || window.hasPrefix(title + separator) { return true }
        guard let cut = window.firstIndex(of: "…") else { return false }
        let rest = window[window.index(after: cut)...]
        let start = window[..<cut].trimmingCharacters(in: .whitespaces)
        return (rest.isEmpty || rest.hasPrefix(separator)) && start.count >= 12 && title.count > start.count && title.hasPrefix(start)
    }

    /// Without the invisible marks that set the direction of right-to-left text.
    private static func plain(_ text: String) -> String {
        let marks: Set<UInt32> = [0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069]
        var out = String.UnicodeScalarView()
        out.append(contentsOf: text.unicodeScalars.filter { !marks.contains($0.value) })
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

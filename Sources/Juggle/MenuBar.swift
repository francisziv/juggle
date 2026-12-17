import AppKit
import Combine

/// Juggle's icon in the menu bar: how many sessions need you, and the app's few switches. It is also the
/// way back to a hidden widget.
final class MenuBarItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: SessionStore
    private let panel: PanelController
    private var watching: AnyCancellable?

    init(store: SessionStore, panel: PanelController) {
        self.store = store
        self.panel = panel
        super.init()
        item.button?.image = Self.icon()
        item.button?.imagePosition = .imageLeading
        item.button?.toolTip = "Juggle"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        // Next to the icon: how many sessions are waiting for you (nothing when none is).
        watching = store.$sessions.receive(on: DispatchQueue.main).sink { [weak self] sessions in
            let waiting = sessions.filter { $0.status == .waiting }.count
            self?.item.button?.title = waiting > 0 ? " \(waiting)" : ""
        }
    }

    /// The menu is put together each time it opens, so it always shows how things stand.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let waiting = store.waitingCount, working = store.thinkingCount, unseen = store.unseenCount
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) need\(waiting == 1 ? "s" : "") you") }
        if working > 0 { parts.append("\(working) working") }
        if unseen > 0 { parts.append("\(unseen) unseen") }
        add(to: menu, parts.isEmpty ? "Nothing running" : parts.joined(separator: " · "))
        menu.addItem(.separator())

        let show = add(to: menu, panel.widgetShown ? "Hide Widget" : "Show Widget", #selector(toggleWidget), key: "j")
        show.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(.separator())

        add(to: menu, "Show As")
        add(to: menu, "Side Strip", #selector(showStrip)).state = panel.style == .strip ? .on : .off
        add(to: menu, "Round Button", #selector(showButton)).state = panel.style == .button ? .on : .off
        menu.addItem(.separator())

        add(to: menu, "List")
        add(to: menu, "Opens on Hover", #selector(listOnHover)).state = panel.keepListOpen ? .off : .on
        add(to: menu, "Always Open", #selector(listAlwaysOpen)).state = panel.keepListOpen ? .on : .off
        menu.addItem(.separator())

        add(to: menu, "Group by Account", #selector(toggleGroups)).state = store.grouped ? .on : .off
        add(to: menu, "Remove Finished Sessions", store.sessions.contains { $0.status == .done && !$0.pinned }
            ? #selector(clearFinished) : nil)
        add(to: menu, "Remove All Sessions…", store.sessions.isEmpty ? nil : #selector(clearAll))
        add(to: menu, "Watch Claude Desktop Chats (Beta)", #selector(toggleDesktop)).state = store.watchDesktop ? .on : .off
        menu.addItem(.separator())
        add(to: menu, "Quit Juggle", #selector(quit), key: "q")
    }

    /// Adds a menu item; one without an action is a label.
    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector? = nil, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        entry.isEnabled = action != nil
        menu.addItem(entry)
        return entry
    }

    @objc private func toggleWidget() { panel.toggleVisibility() }
    @objc private func showStrip() { panel.style = .strip }
    @objc private func showButton() { panel.style = .button }
    @objc private func listOnHover() { panel.keepListOpen = false }
    @objc private func listAlwaysOpen() { panel.keepListOpen = true }
    @objc private func toggleGroups() { store.grouped.toggle() }
    @objc private func clearFinished() { store.clearDone() }
    @objc private func clearAll() { RemoveAllSessions.confirm(store) }
    @objc private func toggleDesktop() { store.watchDesktop.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    /// Juggle's mark for the menu bar: the loop with one ball riding it. A template image, so macOS
    /// colours it like the other icons there (dark bar, light bar, highlighted).
    static func icon() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 16), flipped: false) { rect in
            let reach = 9.5, tall = 1.45
            let middle = rect.midY - 1 // the ball rides on top, so the loop sits a little low
            func point(_ u: Double) -> NSPoint {
                let s = sin(u), c = cos(u), d = 1 + s * s
                return NSPoint(x: rect.midX + reach * c / d, y: middle + reach * tall * s * c / d)
            }
            let loop = NSBezierPath()
            for i in 0...96 {
                let p = point(Double(i) / 96 * 2 * .pi)
                if i == 0 { loop.move(to: p) } else { loop.line(to: p) }
            }
            loop.close()
            loop.lineWidth = 1.5
            loop.lineJoinStyle = .round
            NSColor.black.setStroke()
            loop.stroke()
            // The ball, at the top of the right-hand loop, with a little clear space around it.
            let ball = point(asin((1.0 / 3).squareRoot()))
            func disc(_ radius: Double) -> NSBezierPath {
                NSBezierPath(ovalIn: NSRect(x: ball.x - radius, y: ball.y - radius, width: radius * 2, height: radius * 2))
            }
            NSGraphicsContext.current?.compositingOperation = .clear
            disc(3.8).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            disc(2.4).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// "Remove all sessions…": asks first, since it empties the list.
enum RemoveAllSessions {
    static func confirm(_ store: SessionStore) {
        // After the menu that asked has closed.
        DispatchQueue.main.async {
            let count = store.sessions.count
            guard count > 0 else { return }
            let alert = NSAlert()
            alert.messageText = count == 1 ? "Remove the 1 session?" : "Remove all \(count) sessions?"
            alert.informativeText = "They leave the list. A session comes back only if it gets new activity."
            alert.addButton(withTitle: "Remove")
            alert.addButton(withTitle: "Cancel")
            // Juggle has no Dock icon and its panel never takes focus: bring it forward so the question shows.
            if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
            if alert.runModal() == .alertFirstButtonReturn { store.clearAll() }
        }
    }
}

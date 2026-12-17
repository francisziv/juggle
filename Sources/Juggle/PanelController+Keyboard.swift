import AppKit
import Carbon.HIToolbox

/// The keyboard: ⌃⌥J opens the list with the keyboard on it, ⌃⌥N goes to the next session that needs
/// you. Opened by the mouse, the list never takes the keyboard: your terminal keeps your keystrokes.
///
/// "The list has the keyboard" is "the list's window is key", however that came about (⌃⌥J, or a click
/// in the search box). It ends however the window stops being key: Esc in the empty search box, ⌃⌥J
/// again, a click elsewhere, going to a session, the list closing. Focus stays in the search box all
/// along: ↑, ↓ and Return are caught on their way to it, so typing still searches.
extension PanelController {
    /// Called once, when the panel is set up.
    func watchKeys() {
        let center = NotificationCenter.default
        keys.observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: listPanel, queue: .main) { [weak self] _ in
                self?.keyboardBegan()
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: listPanel, queue: .main) { [weak self] _ in
                self?.keyboardEnded()
            },
        ]
    }

    /// The rows as the list shows them right now (searched, folded).
    private var keyboardRows: [Session] { KeyRules.rows(in: store.groups, folded: store.isFolded) }

    /// The list changed: the selection follows.
    func keysFollowList() {
        keys.update(rows: keyboardRows, query: store.query)
    }

    // MARK: - ⌃⌥J

    /// Opens the list with the keyboard on it; pressed again, closes it and gives the keyboard back.
    /// A list that is open already (under the mouse, or Always Open) takes the keyboard and stays open.
    /// A hidden widget comes out for this one use, and goes again when the list gives the keyboard back.
    func toggleKeyboard() {
        if listPanel.isKeyWindow {
            leaveKeyboard(close: true)
            return
        }
        keepForThisUse()
        if !widgetShown {
            keys.shownForThisUse = true
            setShown(true, remember: false)
        }
        setExpanded(true)
        // Key first: from here on nothing closes the list under the hover rules (it has the keyboard).
        listPanel.makeKey()
        if !listPanel.isKeyWindow { listPanel.makeKeyAndOrderFront(nil) }
        focusSearch(tries: 4)
    }

    /// Ends the keyboard's turn: the search clears, the keyboard goes back to the app that had it, and
    /// (`close`, unless the list is kept open) the list closes.
    func leaveKeyboard(close: Bool) {
        if !store.query.isEmpty { store.query = "" }
        leaveSearch()
        if close, !keepListOpen { setExpanded(false) }
    }

    /// Puts the caret in the search box. The round widget's list may be built only on the next turn,
    /// so this looks again a few times.
    private func focusSearch(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self, self.listPanel.isKeyWindow, let root = self.listPanel.contentView else { return }
            guard let field = Self.searchField(in: root) else {
                if tries > 1 { self.focusSearch(tries: tries - 1) }
                return
            }
            let editing = (self.listPanel.firstResponder as? NSTextView)?.delegate === field
            if !editing { self.listPanel.makeFirstResponder(field) }
        }
    }

    /// The list's search box: the one text field in it that can be typed in.
    private static func searchField(in view: NSView) -> NSTextField? {
        for sub in view.subviews {
            if let field = sub as? NSTextField, field.isEditable { return field }
            if let found = searchField(in: sub) { return found }
        }
        return nil
    }

    /// A widget about to be hidden again (see `keyboardEnded`) stays: the keyboard is back on it.
    private func keepForThisUse() {
        guard let pending = keys.hideAgain else { return }
        pending.cancel()
        keys.hideAgain = nil
        keys.shownForThisUse = true
    }

    private func keyboardBegan() {
        keepForThisUse()
        keys.begin(rows: keyboardRows, query: store.query)
        guard keys.monitor == nil else { return }
        keys.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.listPanel, self.handleKey(event) else { return event }
            return nil
        }
    }

    private func keyboardEnded() {
        if let monitor = keys.monitor {
            NSEvent.removeMonitor(monitor)
            keys.monitor = nil
        }
        keys.end()
        guard keys.shownForThisUse else { return }
        // The widget was hidden before ⌃⌥J: it goes again, once the list has closed.
        keys.shownForThisUse = false
        setExpanded(false)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.keys.hideAgain = nil
            if !self.keys.shownForThisUse { self.setShown(false, remember: false) }
        }
        keys.hideAgain = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// The keys the list takes from the search box. Everything else (letters, Esc, editing keys) goes on
    /// to it as before.
    private func handleKey(_ event: NSEvent) -> Bool {
        // A word being put together with an input method keeps its keys.
        if let editor = listPanel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch (Int(event.keyCode), modifiers) {
        case (kVK_UpArrow, []): keys.move(.up)
        case (kVK_DownArrow, []): keys.move(.down)
        case (kVK_UpArrow, .option): keys.move(.first)
        case (kVK_DownArrow, .option): keys.move(.last)
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): goToSelected()
        default: return false
        }
        return true
    }

    /// Return: the same as a click on the selected row (it is seen now), and the list closes.
    private func goToSelected() {
        guard let id = keys.selected, let session = store.sessions.first(where: { $0.id == id }) else { return }
        leaveKeyboard(close: true)
        store.jump(to: session)
    }

    // MARK: - ⌃⌥N

    /// Goes to the next session that needs you (longest waiting first, then round again), from anywhere,
    /// without opening the list. With none, says so quietly beside the widget.
    func nextNeedsYou() {
        guard let target = NeedsYouOrder.next(after: keys.lastNext, in: store.sessions) else {
            sayNothingNeedsYou()
            return
        }
        keys.lastNext = NeedsYouOrder.Mark(target)
        if listPanel.isKeyWindow { leaveKeyboard(close: true) }
        store.jump(to: target)
    }

    /// "Nothing needs you", beside the widget: level with the strip's mark, or beside the round button.
    /// A hidden widget has a place too: the notice stands where it would be.
    private func sayNothingNeedsYou() {
        layout()
        guard let screen = currentScreen else { return }
        let visible = screen.visibleFrame
        let onLeft: Bool, middle: CGFloat, beside: NSRect
        if style == .strip {
            onLeft = alignRight
            beside = expanded ? listRect : circleRect
            middle = listRect.maxY - Metrics.markSlot
        } else {
            onLeft = circleRect.midX > visible.midX
            beside = circleRect
            middle = circleRect.midY
        }
        let edge = onLeft ? beside.minX - Metrics.gap : beside.maxX + Metrics.gap
        quiet.show("Nothing needs you", edge: edge, middle: middle, onLeft: onLeft)
    }
}

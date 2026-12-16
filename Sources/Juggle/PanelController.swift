import AppKit
import SwiftUI

/// Borderless floating panel that shows on every Space and never activates the app.
/// Only the list takes the keyboard, and only while its search box is in use.
final class FloatingPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Stay exactly where we are put. macOS would otherwise push a window back onto the screen when part
    /// of it is off it, and the list's window has invisible room around the list (for its shadow) that
    /// may be: the list would then slide over the button.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Juggle has no menu bar, so nothing else turns ⌘A, ⌘C, ⌘V, ⌘X and ⌘Z into editing commands
    /// for the search box.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift] else { return false }
        // By key position too, so it also works on a keyboard layout without Latin letters.
        let byCode: [UInt16: String] = [0: "a", 6: "z", 7: "x", 8: "c", 9: "v"]
        let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let key = ["a", "c", "v", "x", "z"].contains(typed) ? typed : (byCode[event.keyCode] ?? "")
        let action: Selector?
        switch (key, flags.contains(.shift)) {
        case ("a", false): action = #selector(NSText.selectAll(_:))
        case ("c", false): action = #selector(NSText.copy(_:))
        case ("v", false): action = #selector(NSText.paste(_:))
        case ("x", false): action = #selector(NSText.cut(_:))
        case ("z", false): action = Selector(("undo:"))
        case ("z", true): action = Selector(("redo:"))
        default: action = nil
        }
        guard let action else { return false }
        return NSApp.sendAction(action, to: nil, from: self)
    }
}

/// Hosting view that reports mouse enter/exit even though the panel is never active.
final class HoverHostingView<Content: View>: NSHostingView<Content> {
    var onHover: ((Bool) -> Void)?
    /// Margin of the window that doesn't count as "over it" (the room left around the list for its shadow).
    var hoverInset: CGFloat = 0
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(
            rect: bounds.insetBy(dx: hoverInset, dy: hoverInset),
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(false)
    }
}

/// What the brief pop-up next to the closed widget shows.
final class ToastModel: ObservableObject {
    @Published var session: Session?
    @Published var text = ""
}

/// The widget: a round button that can be dragged anywhere. Hovering it opens the list of sessions
/// above it (below, when there's no room above). While it's closed, a session that stops working
/// shows its line for a few seconds.
///
/// The button, the list and the pop-up are three separate windows. The button's window never changes
/// size, so the button can't move when the list opens or closes.
final class PanelController: ObservableObject {
    /// The list is open (or opening). Closing sets this to false at once, while the list still fades out.
    private(set) var expanded = false
    /// The list's views exist. They are built just before it opens and kept a little after it closes,
    /// so neither the opening nor the closing animation has to wait for them.
    @Published private(set) var listMounted = false
    /// Where the list sits relative to the button: the list grows out of that side.
    private var listAbove = true
    private var alignRight = true
    /// Height of the scrolling part of the list.
    @Published private(set) var scrollHeight: CGFloat = Metrics.row
    @Published private(set) var dragging = false

    private let panel: FloatingPanel
    private let listPanel: FloatingPanel
    /// The view that holds the list. Opening and closing animate its layer, not its content.
    private var listView = NSView()
    private let toastPanel: FloatingPanel
    private let toast = ToastModel()
    private let store: SessionStore
    private var collapseWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var unmountWork: DispatchWorkItem?
    /// Counts openings and closings, so a step scheduled for an earlier one doesn't act on a later one.
    private var generation = 0
    private var overButton = false
    private var overList = false
    /// Where the round button is on screen.
    private var circleRect = NSRect.zero
    private var dragOffset = CGPoint.zero

    // Which screen the widget lives on, and where on it. Saved, so it stays put
    // no matter which screen you're working on, and survives restarts.
    private var screenID: UInt32? {
        get { UserDefaults.standard.object(forKey: "screenID") as? UInt32 }
        set { UserDefaults.standard.set(newValue, forKey: "screenID") }
    }
    private var xFraction: CGFloat {
        get { (UserDefaults.standard.object(forKey: "xFraction") as? Double).map { CGFloat($0) } ?? 1 }
        set { UserDefaults.standard.set(Double(newValue), forKey: "xFraction") }
    }
    private var yFraction: CGFloat {
        get { (UserDefaults.standard.object(forKey: "yFraction") as? Double).map { CGFloat($0) } ?? 0.2 }
        set { UserDefaults.standard.set(Double(newValue), forKey: "yFraction") }
    }

    init(store: SessionStore) {
        self.store = store
        func makePanel(width: CGFloat, height: CGFloat) -> FloatingPanel {
            let p = FloatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.isMovable = false
            p.appearance = NSAppearance(named: .darkAqua)
            return p
        }
        panel = makePanel(width: Metrics.circle, height: Metrics.circle)
        listPanel = makePanel(width: Metrics.listWidth, height: 300)
        toastPanel = makePanel(width: Metrics.toastWidth, height: Metrics.toast)
        listPanel.allowsKey = true
        listPanel.becomesKeyOnlyIfNeeded = true
        // The list draws its own shadow, so the shadow moves and fades with it.
        listPanel.hasShadow = false
        toastPanel.ignoresMouseEvents = true
        toastPanel.alphaValue = 0

        let buttonHost = HoverHostingView(rootView: WidgetButton(store: store, controller: self))
        buttonHost.sizingOptions = []
        buttonHost.onHover = { [weak self] inside in
            self?.overButton = inside
            self?.hoverChanged()
        }
        panel.contentView = buttonHost

        let listHost = HoverHostingView(rootView: ListWindowView(store: store, controller: self))
        listHost.sizingOptions = [] // the window decides its size; the content follows
        listHost.hoverInset = Metrics.shadowRoom
        listHost.onHover = { [weak self] inside in
            self?.overList = inside
            self?.hoverChanged()
        }
        let stage = NSView(frame: NSRect(x: 0, y: 0, width: Metrics.listWidth, height: 300))
        stage.wantsLayer = true
        listHost.frame = stage.bounds
        listHost.autoresizingMask = [.width, .height]
        listHost.wantsLayer = true
        listHost.alphaValue = 0
        stage.addSubview(listHost)
        listPanel.contentView = stage
        listView = listHost

        let toastHost = NSHostingView(rootView: ToastView(model: toast))
        toastHost.sizingOptions = []
        toastPanel.contentView = toastHost

        store.onChange = { [weak self] in
            DispatchQueue.main.async { self?.storeChanged() }
        }
        store.onNotice = { [weak self] session, text in
            DispatchQueue.main.async { self?.showToast(session, text) }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.layout() }

        layout()
        panel.orderFrontRegardless()
    }

    func toggle() { setExpanded(!expanded) }

    /// Hide the whole widget, or bring it back (keyboard shortcut and right-click menu).
    func toggleVisibility() {
        if panel.isVisible {
            setExpanded(false)
            hideToast()
            panel.orderOut(nil)
        } else {
            show()
        }
    }

    func show() {
        layout()
        panel.orderFrontRegardless()
    }

    // MARK: - Opening and closing the list

    private func hoverChanged() {
        if dragging { return }
        collapseWork?.cancel()
        collapseWork = nil
        if overButton || overList {
            setExpanded(true)
        } else {
            // While something is typed in the search box, the list stays open (Esc clears the search).
            guard store.query.isEmpty else { return }
            // A short delay: time to cross from the button to the list, and no flicker at the edges.
            let work = DispatchWorkItem { [weak self] in
                self?.collapseWork = nil
                self?.setExpanded(false)
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func storeChanged() {
        layout()
        // The search was just cleared with the mouse already away: close as if it had left now.
        if expanded, store.query.isEmpty, !overButton, !overList, collapseWork == nil { hoverChanged() }
    }

    private func setExpanded(_ value: Bool, animated: Bool = true) {
        collapseWork?.cancel()
        collapseWork = nil
        guard value != expanded else { return }
        generation += 1
        let current = generation
        unmountWork?.cancel()
        unmountWork = nil
        if value {
            guard panel.isVisible else { return }
            hideToast()
            expanded = true
            // 1. Build the list (still invisible) and put its window in place, under the button's.
            listMounted = true
            layout()
            listPanel.order(.below, relativeTo: panel.windowNumber)
            // 2. On the next turn, with the list built, let it spring in. Starting the animation only now
            //    keeps the building out of it, and a list that was closing turns around from where it is.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current else { return }
                self.animateList(open: true)
            }
        } else {
            expanded = false
            overList = false
            let finish = { [weak self] in
                guard let self, self.generation == current else { return }
                // Closing the list's window also hands the keyboard back, if the search box had it.
                self.listPanel.orderOut(nil)
                if !self.store.query.isEmpty { self.store.query = "" }
                // Keep the views a while: opening again soon is then instant.
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.generation == current else { return }
                    self.listMounted = false
                }
                self.unmountWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
            }
            if animated {
                // The list fades and settles back toward the button; only then is its window taken away.
                animateList(open: false, completion: finish)
            } else {
                listView.layer?.removeAllAnimations()
                listView.alphaValue = 0
                finish()
            }
        }
    }

    /// Where the list is while hidden: a little smaller and a little nearer to the button, shrunk toward
    /// the button's side. With "Reduce motion" on it does not move at all, it only fades.
    private func restingTransform(of layer: CALayer) -> CATransform3D {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return CATransform3DIdentity }
        let frame = layer.frame, room = Metrics.shadowRoom
        let scale: CGFloat = 0.96, slide: CGFloat = 8
        // Layers count y upward unless a parent is flipped.
        let yUp = !(layer.superlayer?.contentsAreFlipped() ?? false)
        let buttonIsLow = listAbove == yUp
        let pivot = CGPoint(
            x: alignRight ? frame.maxX - room - Metrics.circle / 2 : frame.minX + room + Metrics.circle / 2,
            y: buttonIsLow ? frame.minY + room : frame.maxY - room
        )
        var t = CATransform3DMakeScale(scale, scale, 1)
        t.m41 = (pivot.x - layer.position.x) * (1 - scale)
        t.m42 = (pivot.y - layer.position.y) * (1 - scale) + (buttonIsLow ? -slide : slide)
        return t
    }

    /// Opening and closing are Core Animation on the list's layer: the system moves and fades the
    /// finished picture of the list, so it stays smooth even while the app itself is busy, and
    /// the list's content is not laid out or drawn again for any frame of it.
    private func animateList(open: Bool, completion: (() -> Void)? = nil) {
        guard let layer = listView.layer else {
            listView.alphaValue = open ? 1 : 0
            completion?()
            return
        }
        listPanel.contentView?.layoutSubtreeIfNeeded()
        let resting = restingTransform(of: layer)
        // Start from what is on screen right now, so a change of mind mid-way turns around smoothly.
        let moving = layer.animation(forKey: "list.move") != nil || layer.animation(forKey: "list.fade") != nil
        let shown = layer.presentation()
        let fromOpacity = moving ? (shown?.opacity ?? layer.opacity) : (open ? 0 : layer.opacity)
        let fromTransform = moving ? (shown?.transform ?? resting) : (open ? resting : CATransform3DIdentity)
        layer.removeAnimation(forKey: "list.move")
        layer.removeAnimation(forKey: "list.fade")

        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        listView.alphaValue = open ? 1 : 0

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity
        fade.toValue = open ? 1 : 0
        let move: CABasicAnimation
        if open {
            // A quick spring with almost no overshoot: it arrives, it doesn't bounce.
            let spring = CASpringAnimation(keyPath: "transform")
            spring.mass = 1
            spring.stiffness = 520
            spring.damping = 40
            spring.duration = min(spring.settlingDuration, 0.6)
            move = spring
            fade.duration = 0.14
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        } else {
            move = CABasicAnimation(keyPath: "transform")
            move.duration = 0.14
            move.timingFunction = CAMediaTimingFunction(name: .easeIn)
            fade.duration = 0.14
            fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
            // Stay in the resting place until the window is taken away.
            move.fillMode = .forwards
            move.isRemovedOnCompletion = false
        }
        move.fromValue = NSValue(caTransform3D: fromTransform)
        move.toValue = NSValue(caTransform3D: open ? CATransform3DIdentity : resting)
        layer.add(move, forKey: "list.move")
        layer.add(fade, forKey: "list.fade")
        CATransaction.commit()
    }

    // MARK: - Dragging

    /// Called continuously while the round button is dragged: it follows the mouse.
    func dragChanged() {
        let mouse = NSEvent.mouseLocation
        if !dragging {
            setExpanded(false, animated: false)
            hideToast()
            dragOffset = CGPoint(x: mouse.x - circleRect.minX, y: mouse.y - circleRect.minY)
            dragging = true
        }
        circleRect.origin = NSPoint(x: mouse.x - dragOffset.x, y: mouse.y - dragOffset.y)
        panel.setFrameOrigin(circleRect.origin)
    }

    /// On release: the widget stays where it was dropped (kept inside the screen).
    func dragEnded() {
        guard dragging else { return }
        dragging = false
        let center = NSPoint(x: circleRect.midX, y: circleRect.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? currentScreen
        if let screen {
            screenID = Self.id(of: screen)
            let visible = screen.visibleFrame
            xFraction = min(max((center.x - visible.minX) / max(visible.width, 1), 0), 1)
            yFraction = min(max((center.y - visible.minY) / max(visible.height, 1), 0), 1)
        }
        layout()
    }

    private static func id(of screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// The saved screen if it's still connected; otherwise the main screen.
    private var currentScreen: NSScreen? {
        if let id = screenID, let s = NSScreen.screens.first(where: { Self.id(of: $0) == id }) { return s }
        return NSScreen.screens.first ?? NSScreen.main
    }

    // MARK: - Layout

    private func layout() {
        if dragging { return }
        guard let screen = currentScreen else { return }
        if screenID == nil { screenID = Self.id(of: screen) }
        let visible = screen.visibleFrame
        let d = Metrics.circle, inset = Metrics.edge

        // The round button: at its saved place, always fully on screen.
        let cx = min(max(visible.minX + visible.width * xFraction, visible.minX + inset + d / 2), visible.maxX - inset - d / 2)
        let cy = min(max(visible.minY + visible.height * yFraction, visible.minY + inset + d / 2), visible.maxY - inset - d / 2)
        // On whole points: windows are placed on whole points anyway, and the list is measured from here.
        circleRect = NSRect(x: (cx - d / 2).rounded(), y: (cy - d / 2).rounded(), width: d, height: d)
        if panel.frame != circleRect { panel.setFrame(circleRect, display: true) }

        guard expanded else { return }

        // The list: above the button when it fits there (or there's more room), else below.
        // Its height follows all the sessions, not the search result, so it holds still while you type.
        let rows = Metrics.rowsHeight(store.groupSizes)
        let cards = CGFloat((store.firstWaiting != nil ? 1 : 0) + (store.desktopNeedsPermission ? 1 : 0))
            * (Metrics.cardTop + Metrics.card)
        let fixed = Metrics.header + Metrics.search + cards + Metrics.bottom
        let wanted = min(fixed + rows, Metrics.maxListHeight)
        let spaceAbove = (visible.maxY - inset - circleRect.maxY - Metrics.gap).rounded(.down)
        let spaceBelow = (circleRect.minY - Metrics.gap - (visible.minY + inset)).rounded(.down)
        let above = spaceAbove >= wanted || spaceAbove >= spaceBelow
        if above != listAbove { listAbove = above }
        let right = cx > visible.midX
        if right != alignRight { alignRight = right }
        let height = max(min(wanted, above ? spaceAbove : spaceBelow), fixed + Metrics.row)
        let scroll = height - fixed
        if scroll != scrollHeight { scrollHeight = scroll }

        let x = right ? circleRect.maxX - Metrics.listWidth : circleRect.minX
        let listRect = NSRect(
            x: min(max(x, visible.minX + inset), visible.maxX - inset - Metrics.listWidth),
            y: above ? circleRect.maxY + Metrics.gap : circleRect.minY - Metrics.gap - height,
            width: Metrics.listWidth,
            height: height
        )
        // The window is larger than the list by the room its shadow needs.
        let frame = listRect.insetBy(dx: -Metrics.shadowRoom, dy: -Metrics.shadowRoom)
        if listPanel.frame != frame { listPanel.setFrame(frame, display: true) }
    }

    // MARK: - The brief pop-up

    /// A session just finished, hit an error or needs the user: say so next to the closed widget.
    private func showToast(_ session: Session, _ text: String) {
        guard !expanded, !dragging, panel.isVisible, let screen = currentScreen else { return }
        toast.session = session
        toast.text = text
        let visible = screen.visibleFrame
        let above = circleRect.maxY + Metrics.gap + Metrics.toast <= visible.maxY - Metrics.edge
        let x = circleRect.midX > visible.midX ? circleRect.maxX - Metrics.toastWidth : circleRect.minX
        let frame = NSRect(
            x: min(max(x, visible.minX + Metrics.edge), visible.maxX - Metrics.edge - Metrics.toastWidth),
            y: above ? circleRect.maxY + Metrics.gap : circleRect.minY - Metrics.gap - Metrics.toast,
            width: Metrics.toastWidth,
            height: Metrics.toast
        )
        toastPanel.setFrame(frame, display: true)
        toastPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            toastPanel.animator().alphaValue = 1
        }
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hideToast() }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func hideToast() {
        toastWork?.cancel()
        toastWork = nil
        guard toastPanel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            toastPanel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.toastWork == nil else { return }
            self.toastPanel.orderOut(nil)
        })
    }
}

/// Fixed sizes shared by the panel and the SwiftUI views, so the window always fits its content.
enum Metrics {
    /// The round button.
    static let circle: CGFloat = 56
    /// Between the button and the list or pop-up.
    static let gap: CGFloat = 8
    /// Closest the widget gets to the screen's edge.
    static let edge: CGFloat = 10
    static let listWidth: CGFloat = 360
    /// Room around the list, inside its window, for the list's shadow and its opening movement.
    static let shadowRoom: CGFloat = 30
    static let maxListHeight: CGFloat = 640
    // The list's grid. Filled shapes (search box, row highlight, cards) start `gutter` from the list's
    // edge, and what is inside them starts `inner` further in. So every symbol stands in one column
    // (from `margin`, `symbol` wide), every text starts on one line after it, and whatever is at the
    // right ends `margin` from the right edge. The top keeps the same distance as the sides.
    static let gutter: CGFloat = 8
    static let inner: CGFloat = 6
    static let margin: CGFloat = gutter + inner
    /// The mark in the header, the status symbol of a row, the symbol of a card.
    static let symbol: CGFloat = 32
    static let symbolGap: CGFloat = 10
    /// Header: the margin above it, the mark, and the gap to the search box.
    static let header: CGFloat = margin + symbol + 10
    static let searchField: CGFloat = 32
    /// The search box and the gap under it.
    static let search: CGFloat = searchField + 6
    static let groupLabel: CGFloat = 26
    static let row: CGFloat = 48
    static let rowSpacing: CGFloat = 2
    static let cardTop: CGFloat = 8
    static let card: CGFloat = 52
    static let bottom: CGFloat = gutter
    static let toast: CGFloat = 58
    static let toastWidth: CGFloat = 320

    /// Height of the sessions, given how many each group has.
    static func rowsHeight(_ groups: [Int]) -> CGFloat {
        if groups.isEmpty { return row } // the empty state takes one row
        return groups.reduce(0) { $0 + groupLabel + CGFloat($1) * row + CGFloat(max($1 - 1, 0)) * rowSpacing }
    }
}

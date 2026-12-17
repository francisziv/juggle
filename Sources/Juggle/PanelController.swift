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

/// What Juggle keeps on screen.
enum WidgetStyle: String {
    /// A narrow strip at the screen's edge with an icon per session.
    case strip
    /// A round button that can sit anywhere.
    case button
}

/// One pop-up: a session that just stopped, and what happened.
struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    let session: Session
    let text: String
}

/// The pop-ups next to the closed widget, newest first.
final class ToastModel: ObservableObject {
    @Published var items: [ToastItem] = []
    /// The mouse is on the stack: the pop-ups are spread out, and stay.
    @Published var expanded = false
    /// The stack sits above the button (else below it).
    @Published var above = true
    var onHover: ((Bool) -> Void)?
    var onOpen: ((ToastItem) -> Void)?
    var onClose: ((ToastItem) -> Void)?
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
    /// Where the list is on screen while open (without the room around it for its shadow).
    private var listRect = NSRect.zero
    private var hoverWatch: Timer?
    private var listDragStart: (mouse: NSPoint, widget: NSPoint, list: NSPoint)?
    private var alignRight = true
    /// Height of the scrolling part of the list.
    @Published private(set) var scrollHeight: CGFloat = Metrics.row
    @Published private(set) var dragging = false
    /// The list stays open for as long as the widget shows. Otherwise it opens under the mouse only.
    @Published var keepListOpen = UserDefaults.standard.bool(forKey: "keepListOpen") {
        didSet {
            guard keepListOpen != oldValue else { return }
            UserDefaults.standard.set(keepListOpen, forKey: "keepListOpen")
            if keepListOpen { setExpanded(true) } else { hoverChanged() }
        }
    }
    /// What stays on screen: the side strip (an icon per session, at the screen's edge) or the round button.
    @Published var style = WidgetStyle(rawValue: UserDefaults.standard.string(forKey: "widgetStyle") ?? "") ?? .strip {
        didSet {
            guard style != oldValue else { return }
            UserDefaults.standard.set(style.rawValue, forKey: "widgetStyle")
            setExpanded(false, animated: false)
            hideToast()
            layout()
            if keepListOpen { setExpanded(true) }
        }
    }
    /// The widget is on screen (it can be hidden from the menu bar, its own menu, or with ⌃⌥J).
    @Published private(set) var widgetShown = !UserDefaults.standard.bool(forKey: "widgetHidden")

    private let panel: FloatingPanel
    private let listPanel: FloatingPanel
    /// The view that holds the list. Opening and closing animate its layer, not its content.
    private var listView = NSView()
    private let toastPanel: FloatingPanel
    private let toast = ToastModel()
    private let store: SessionStore
    private var collapseWork: DispatchWorkItem?
    private var toastTimers: [UUID: DispatchWorkItem] = [:]
    private let startedAt = Date()
    private var toastHoverWork: DispatchWorkItem?
    private var toastGeneration = 0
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
        // A little larger than the button: the "unseen" count sits on its rim and reaches past it.
        panel = makePanel(width: Metrics.circle + 2 * Metrics.badgeRoom, height: Metrics.circle + 2 * Metrics.badgeRoom)
        listPanel = makePanel(width: Metrics.listWidth, height: 300)
        toastPanel = makePanel(width: Metrics.toastWidth, height: Metrics.toast)
        // The pop-ups draw their own shadows, so a shadow moves and shrinks with its pop-up.
        toastPanel.hasShadow = false
        listPanel.allowsKey = true
        listPanel.becomesKeyOnlyIfNeeded = true
        // The list draws its own shadow, so the shadow moves and fades with it.
        listPanel.hasShadow = false

        let buttonHost = HoverHostingView(rootView: WidgetView(store: store, controller: self))
        buttonHost.sizingOptions = []
        buttonHost.hoverInset = Metrics.badgeRoom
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

        let toastHost = NSHostingView(rootView: ToastStack(model: toast))
        toastHost.sizingOptions = []
        toastPanel.contentView = toastHost
        toast.onHover = { [weak self] inside in self?.toastHoverChanged(inside) }
        toast.onClose = { [weak self] item in self?.dismissToast(item.id) }
        toast.onOpen = { [weak self] item in
            self?.dismissToast(item.id)
            self?.store.jump(to: item.session)
        }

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
        if widgetShown {
            panel.orderFrontRegardless()
            if keepListOpen { DispatchQueue.main.async { [weak self] in self?.setExpanded(true) } }
        }
    }

    /// A click on the button. With the list kept open there is nothing to toggle.
    func toggle() {
        if !keepListOpen { setExpanded(!expanded) }
    }

    /// Hide the whole widget, or bring it back (menu bar, keyboard shortcut, right-click menu).
    /// Hidden stays hidden the next time Juggle starts: the menu bar icon brings it back.
    func toggleVisibility() { setShown(!panel.isVisible) }

    func show() { setShown(true) }

    private func setShown(_ shown: Bool) {
        if shown {
            layout()
            panel.orderFrontRegardless()
            if keepListOpen { setExpanded(true) }
        } else {
            setExpanded(false)
            hideToast()
            panel.orderOut(nil)
        }
        if widgetShown != shown {
            widgetShown = shown
            UserDefaults.standard.set(!shown, forKey: "widgetHidden")
        }
    }

    // MARK: - Opening and closing the list

    private func hoverChanged() {
        if dragging { return }
        if style == .strip {
            // The list opens over the strip, so the two windows' enter and exit events overlap and can
            // go missing. Where the mouse is settles it.
            let mouse = NSEvent.mouseLocation
            overButton = panel.isVisible && NSMouseInRect(mouse, circleRect, false)
            overList = expanded && NSMouseInRect(mouse, listRect, false)
        }
        if overButton || overList || keepListOpen {
            collapseWork?.cancel()
            collapseWork = nil
            setExpanded(true)
        } else {
            // While something is typed in the search box, the list stays open (Esc clears the search).
            // A close that is already on its way stays on its way.
            guard store.query.isEmpty, collapseWork == nil else { return }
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
        if expanded, !keepListOpen, store.query.isEmpty, !overButton, !overList, collapseWork == nil { hoverChanged() }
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
            // 1. Build the list (still invisible) and put its window in place: under the button's, or
            //    over the strip, which it grows out of.
            listMounted = true
            layout()
            listPanel.order(style == .strip ? .above : .below, relativeTo: panel.windowNumber)
            if style == .strip {
                // Keep checking where the mouse is while the list covers the strip (see hoverChanged).
                hoverWatch?.invalidate()
                let watch = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.hoverChanged() }
                RunLoop.main.add(watch, forMode: .common)
                hoverWatch = watch
            }
            // 2. On the next turn, with the list built, let it spring in. Starting the animation only now
            //    keeps the building out of it, and a list that was closing turns around from where it is.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current else { return }
                self.animateList(open: true)
            }
        } else {
            expanded = false
            overList = false
            hoverWatch?.invalidate()
            hoverWatch = nil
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
                listView.layer?.mask = nil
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
        if style == .strip {
            growList(layer, open: open, completion: completion)
            return
        }
        layer.mask = nil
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

    /// The strip's way of opening: the list lies over the strip, and what shows of it grows from the
    /// strip's own outline to the whole list (and shrinks back to it). Nothing in the list moves or is
    /// drawn again; only the window onto it changes, so it reads as the strip itself widening.
    private func growList(_ layer: CALayer, open: Bool, completion: (() -> Void)?) {
        layer.removeAnimation(forKey: "list.move")
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // The strip's outline and the whole list, in the list layer's own coordinates.
        var small = circleRect.offsetBy(dx: -listPanel.frame.minX, dy: -listPanel.frame.minY)
        if layer.contentsAreFlipped() { small.origin.y = layer.bounds.height - small.maxY }
        let smallPath = CGPath(roundedRect: small, cornerWidth: 16, cornerHeight: 16, transform: nil)
        let fullPath = CGPath(roundedRect: layer.bounds, cornerWidth: 16, cornerHeight: 16, transform: nil)

        let old = layer.mask as? CAShapeLayer
        let moving = old?.animation(forKey: "grow") != nil || layer.animation(forKey: "list.fade") != nil
        let fromPath = moving ? (old?.presentation()?.path ?? smallPath) : (open ? smallPath : fullPath)
        let fromOpacity = moving ? (layer.presentation()?.opacity ?? layer.opacity) : (open ? 0 : layer.opacity)
        layer.removeAnimation(forKey: "list.fade")

        let mask = CAShapeLayer()
        mask.frame = layer.bounds
        mask.path = open ? fullPath : smallPath
        let current = generation
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            // Fully open, the list needs no window onto it (and must not keep one: it changes size).
            if open, let self, self.generation == current, self.expanded { layer.mask = nil }
            completion?()
        }
        layer.mask = still ? nil : mask
        listView.alphaValue = open ? 1 : 0

        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = fromPath
        grow.toValue = open ? fullPath : smallPath
        grow.duration = open ? 0.34 : 0.22
        grow.timingFunction = open ? CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                                   : CAMediaTimingFunction(controlPoints: 0.4, 0, 0.6, 1)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity
        fade.toValue = open ? 1 : 0
        if open {
            fade.duration = 0.12
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        } else {
            // It shrinks first and only fades as it reaches the strip, which is waiting underneath.
            fade.duration = 0.22
            fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.7, 0, 1, 1)
        }
        mask.add(grow, forKey: "grow")
        layer.add(fade, forKey: "list.fade")
        CATransaction.commit()
    }

    // MARK: - Dragging

    /// The open list is dragged by its header (strip mode, where the list covers the strip): strip and
    /// list move together, and on release the strip settles on the nearer edge.
    func listDragChanged() {
        guard style == .strip, expanded || listDragStart != nil else { return }
        let mouse = NSEvent.mouseLocation
        if listDragStart == nil {
            hideToast()
            dragging = true
            listDragStart = (mouse, panel.frame.origin, listPanel.frame.origin)
        }
        guard let start = listDragStart else { return }
        let dx = mouse.x - start.mouse.x, dy = mouse.y - start.mouse.y
        panel.setFrameOrigin(NSPoint(x: start.widget.x + dx, y: start.widget.y + dy))
        listPanel.setFrameOrigin(NSPoint(x: start.list.x + dx, y: start.list.y + dy))
        circleRect.origin = NSPoint(x: start.widget.x + dx + Metrics.badgeRoom, y: start.widget.y + dy + Metrics.badgeRoom)
    }

    func listDragEnded() {
        guard listDragStart != nil else { return }
        listDragStart = nil
        dragEnded()
        hoverChanged()
    }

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
        panel.setFrameOrigin(NSPoint(x: circleRect.minX - Metrics.badgeRoom, y: circleRect.minY - Metrics.badgeRoom))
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
        if keepListOpen { setExpanded(true) }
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
        if style == .strip {
            layoutStrip(in: visible)
            return
        }

        // The round button: at its saved place, always fully on screen.
        let cx = min(max(visible.minX + visible.width * xFraction, visible.minX + inset + d / 2), visible.maxX - inset - d / 2)
        let cy = min(max(visible.minY + visible.height * yFraction, visible.minY + inset + d / 2), visible.maxY - inset - d / 2)
        // On whole points: windows are placed on whole points anyway, and the list is measured from here.
        circleRect = NSRect(x: (cx - d / 2).rounded(), y: (cy - d / 2).rounded(), width: d, height: d)
        let buttonFrame = circleRect.insetBy(dx: -Metrics.badgeRoom, dy: -Metrics.badgeRoom)
        if panel.frame != buttonFrame { panel.setFrame(buttonFrame, display: true) }

        guard expanded else { return }

        // The list: above the button when it fits there (or there's more room), else below.
        // Its height follows all the sessions, not the search result, so it holds still while you type.
        let rows = Metrics.rowsHeight(store.groupSizes, pinned: store.pinnedCount)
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
        listRect = NSRect(
            x: min(max(x, visible.minX + inset), visible.maxX - inset - Metrics.listWidth),
            y: above ? circleRect.maxY + Metrics.gap : circleRect.minY - Metrics.gap - height,
            width: Metrics.listWidth,
            height: height
        )
        // The window is larger than the list by the room its shadow needs.
        let frame = listRect.insetBy(dx: -Metrics.shadowRoom, dy: -Metrics.shadowRoom)
        if listPanel.frame != frame { listPanel.setFrame(frame, display: true) }
    }

    /// The side strip: on the screen's left or right edge (the nearer one to where it was dropped), at the
    /// height it was dropped at. The list opens over it.
    private func layoutStrip(in visible: NSRect) {
        let inset = Metrics.edge, width = Metrics.strip
        let strip = store.stripSessions()
        let height = Metrics.stripHeight(icons: strip.shown.count, more: strip.hidden > 0)
        let right = xFraction > 0.5
        if right != alignRight { alignRight = right }
        let cy = min(max(visible.minY + visible.height * yFraction, visible.minY + inset + height / 2), visible.maxY - inset - height / 2)
        circleRect = NSRect(x: right ? visible.maxX - inset - width : visible.minX + inset,
                            y: (cy - height / 2).rounded(), width: width, height: height)
        let stripFrame = circleRect.insetBy(dx: -Metrics.badgeRoom, dy: -Metrics.badgeRoom)
        if panel.frame != stripFrame { panel.setFrame(stripFrame, display: true) }

        guard expanded else { return }
        let rows = Metrics.rowsHeight(store.groupSizes, pinned: store.pinnedCount)
        let cards = CGFloat((store.firstWaiting != nil ? 1 : 0) + (store.desktopNeedsPermission ? 1 : 0))
            * (Metrics.cardTop + Metrics.card)
        let fixed = Metrics.header + Metrics.search + cards + Metrics.bottom
        let room = (visible.height - 2 * inset).rounded(.down)
        let listHeight = max(min(fixed + rows, Metrics.maxListHeight, room), fixed + Metrics.row)
        let scroll = listHeight - fixed
        if scroll != scrollHeight { scrollHeight = scroll }
        // Over the strip: the same outer edge and the same top (moved up only as far as the screen's
        // bottom edge demands), so the list is the strip grown wider and taller.
        listRect = NSRect(
            x: right ? circleRect.maxX - Metrics.listWidth : circleRect.minX,
            y: max(min(circleRect.maxY, visible.maxY - inset) - listHeight, visible.minY + inset).rounded(),
            width: Metrics.listWidth,
            height: listHeight
        )
        let frame = listRect.insetBy(dx: -Metrics.shadowRoom, dy: -Metrics.shadowRoom)
        if listPanel.frame != frame { listPanel.setFrame(frame, display: true) }
    }

    // MARK: - Pop-ups

    /// How long a pop-up stays.
    private static let toastTime: TimeInterval = 5

    private func showToast(_ session: Session, _ text: String) {
        // Only news: what Juggle learns while it is starting up is the state of things, not an event.
        guard Date().timeIntervalSince(startedAt) > 5 else { return }
        guard !expanded, !dragging, panel.isVisible, currentScreen != nil else { return }
        toastGeneration += 1
        let item = ToastItem(session: session, text: text)
        // News about a session replaces what was showing about it.
        let stale = toast.items.filter { $0.session.id == session.id }.map(\.id)
        stale.forEach { toastTimers.removeValue(forKey: $0)?.cancel() }
        layoutToasts(count: toast.items.count - stale.count + 1)
        toastPanel.orderFrontRegardless()
        withAnimation(ToastStack.motion) {
            toast.items.removeAll { stale.contains($0.id) }
            toast.items.insert(item, at: 0)
            // Past the three that show, a few wait their turn; older ones than that are let go.
            if toast.items.count > 6 { toast.items.removeLast(toast.items.count - 6) }
        }
        if !toast.expanded { startToastTimer(item.id) }
    }

    private func startToastTimer(_ id: UUID) {
        toastTimers[id]?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismissToast(id) }
        toastTimers[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.toastTime, execute: work)
    }

    private func dismissToast(_ id: UUID) {
        toastTimers.removeValue(forKey: id)?.cancel()
        guard toast.items.contains(where: { $0.id == id }) else { return }
        toastGeneration += 1
        let current = toastGeneration
        withAnimation(ToastStack.motion) { toast.items.removeAll { $0.id == id } }
        // Once the leaving animation is over: fit the window to what is left, or take it away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            guard let self, self.toastGeneration == current else { return }
            if self.toast.items.isEmpty {
                self.toast.expanded = false
                self.toastPanel.orderOut(nil)
            } else {
                self.layoutToasts(count: self.toast.items.count)
            }
        }
    }

    /// The mouse came onto the stack or left it. On it, the pop-ups spread out and their clocks stop;
    /// when it leaves, they gather again and each gets its full time back.
    private func toastHoverChanged(_ inside: Bool) {
        toastHoverWork?.cancel()
        toastHoverWork = nil
        if inside {
            guard !toast.expanded, !toast.items.isEmpty else { return }
            toastTimers.values.forEach { $0.cancel() }
            toastTimers = [:]
            toastGeneration += 1
            layoutToasts(count: toast.items.count, expanded: true) // room first, then the movement
            withAnimation(ToastStack.motion) { toast.expanded = true }
        } else {
            // A moment's grace, so crossing the edge of the stack doesn't fold it.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.toast.expanded else { return }
                self.toastGeneration += 1
                let current = self.toastGeneration
                withAnimation(ToastStack.motion) { self.toast.expanded = false }
                self.toast.items.forEach { self.startToastTimer($0.id) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                    guard let self, self.toastGeneration == current, !self.toast.items.isEmpty else { return }
                    self.layoutToasts(count: self.toast.items.count)
                }
            }
            toastHoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
        }
    }

    /// Places the pop-ups' window next to the button, just large enough for the stack as it is
    /// (or is about to be). It only ever grows before a movement and shrinks after one.
    private func layoutToasts(count: Int, expanded: Bool? = nil) {
        guard let screen = currentScreen else { return }
        let visible = screen.visibleFrame
        let spread = expanded ?? toast.expanded
        let tallest = ToastStack.height(count: ToastStack.limit, expanded: true)
        let height = max(ToastStack.height(count: count, expanded: spread),
                         toastPanel.isVisible ? ToastStack.height(count: toast.items.count, expanded: toast.expanded) : 0)
        if style == .strip {
            // Beside the strip, from its top down (from its bottom up when there is no room below).
            let down = circleRect.maxY - tallest >= visible.minY + Metrics.edge
            if toast.above == down { toast.above = !down }
            let stack = NSRect(
                x: alignRight ? circleRect.minX - Metrics.gap - Metrics.toastWidth : circleRect.maxX + Metrics.gap,
                y: down ? circleRect.maxY - height : circleRect.minY,
                width: Metrics.toastWidth,
                height: height
            )
            let frame = stack.insetBy(dx: -Metrics.toastRoom, dy: -Metrics.toastRoom)
            if toastPanel.frame != frame { toastPanel.setFrame(frame, display: true) }
            return
        }
        let above = circleRect.maxY + Metrics.gap + tallest <= visible.maxY - Metrics.edge
        if toast.above != above { toast.above = above }
        let x = circleRect.midX > visible.midX ? circleRect.maxX - Metrics.toastWidth : circleRect.minX
        let stack = NSRect(
            x: min(max(x, visible.minX + Metrics.edge), visible.maxX - Metrics.edge - Metrics.toastWidth),
            y: above ? circleRect.maxY + Metrics.gap : circleRect.minY - Metrics.gap - height,
            width: Metrics.toastWidth,
            height: height
        )
        let frame = stack.insetBy(dx: -Metrics.toastRoom, dy: -Metrics.toastRoom)
        if toastPanel.frame != frame { toastPanel.setFrame(frame, display: true) }
    }

    /// Takes every pop-up away at once (the list is opening, or the widget is being moved or hidden).
    private func hideToast() {
        toastHoverWork?.cancel()
        toastHoverWork = nil
        toastTimers.values.forEach { $0.cancel() }
        toastTimers = [:]
        toastGeneration += 1
        guard toastPanel.isVisible || !toast.items.isEmpty else { return }
        toast.items = []
        toast.expanded = false
        toastPanel.orderOut(nil)
    }
}

/// Fixed sizes shared by the panel and the SwiftUI views, so the window always fits its content.
enum Metrics {
    /// The round button.
    static let circle: CGFloat = 56
    /// The side strip: its width, its icons, the room between and around them, and how many it shows.
    static let strip: CGFloat = 44
    static let stripIcon: CGFloat = 28
    static let stripSpacing: CGFloat = 6
    static let stripPad: CGFloat = 8
    static let stripMark: CGFloat = 28
    static let stripMore: CGFloat = 14
    static let stripLimit = 10

    static func stripHeight(icons: Int, more: Bool) -> CGFloat {
        2 * stripPad + stripMark + CGFloat(icons) * (stripSpacing + stripIcon) + (more ? stripSpacing + stripMore : 0)
    }
    /// Room around the button, inside its window, for the count that sits on its rim.
    static let badgeRoom: CGFloat = 8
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
    /// Room around the pop-ups, inside their window, for their shadows.
    static let toastRoom: CGFloat = 18
    static let toastWidth: CGFloat = 320

    /// Height of the sessions, given how many each group has.
    /// Above the pinned rows, which have no header.
    static let pinnedTop: CGFloat = 4

    static func rowsHeight(_ groups: [Int], pinned: Int = 0) -> CGFloat {
        if groups.isEmpty && pinned == 0 { return row } // the empty state takes one row
        let top = pinned > 0 ? pinnedTop + CGFloat(pinned) * row + CGFloat(pinned - 1) * rowSpacing : 0
        return groups.reduce(top) { $0 + groupLabel + CGFloat($1) * row + CGFloat(max($1 - 1, 0)) * rowSpacing }
    }
}

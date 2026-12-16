import AppKit
import SwiftUI

/// Borderless floating panel that shows on every Space and never activates the app.
/// It takes the keyboard only while the search box is in use.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosting view that reports mouse enter/exit even though the panel is never active.
final class HoverHostingView<Content: View>: NSHostingView<Content> {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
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
final class PanelController: ObservableObject {
    /// The list is showing.
    @Published private(set) var expanded = false
    /// Where the list opens relative to the round button.
    @Published private(set) var listAbove = true
    @Published private(set) var alignRight = true
    /// Height of the scrolling part of the list.
    @Published private(set) var scrollHeight: CGFloat = Metrics.row
    @Published private(set) var dragging = false

    private let panel: FloatingPanel
    private let toastPanel: NSPanel
    private let toast = ToastModel()
    private let store: SessionStore
    private var collapseWork: DispatchWorkItem?
    private var shrinkWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    /// The window is sized for the list (it stays so a moment longer than `expanded`, while the list fades out).
    private var windowExpanded = false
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
        panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.circle, height: Metrics.circle),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toastPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.toastWidth, height: Metrics.toast),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        for p in [panel, toastPanel] {
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.isMovable = false
            p.appearance = NSAppearance(named: .darkAqua)
        }
        panel.becomesKeyOnlyIfNeeded = true
        toastPanel.ignoresMouseEvents = true
        toastPanel.alphaValue = 0

        let host = HoverHostingView(rootView: WidgetView(store: store, controller: self))
        host.sizingOptions = [] // the window decides its size; the content follows
        host.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        panel.contentView = host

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

    private func hoverChanged(_ inside: Bool) {
        if dragging { return }
        collapseWork?.cancel()
        if inside {
            setExpanded(true)
        } else {
            // While something is typed in the search box, the list stays open (Esc clears the search).
            guard store.query.isEmpty else { return }
            // Small delay so the list doesn't flicker when the mouse brushes the edge.
            let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func storeChanged() {
        layout()
        // The search was just cleared with the mouse already away: close as if it had left now.
        if expanded, store.query.isEmpty, !panel.frame.contains(NSEvent.mouseLocation), collapseWork == nil {
            hoverChanged(false)
        }
    }

    private func setExpanded(_ value: Bool) {
        collapseWork?.cancel()
        collapseWork = nil
        guard value != expanded else { return }
        shrinkWork?.cancel()
        if value {
            hideToast()
            windowExpanded = true
            layout() // make room first, then let the list appear in it
            withAnimation(.easeOut(duration: 0.16)) { expanded = true }
        } else {
            withAnimation(.easeIn(duration: 0.14)) { expanded = false }
            if !store.query.isEmpty { store.query = "" }
            // Shrink the window to the round button once the list has faded out.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.windowExpanded = false
                self.releaseKeyboard()
                self.layout()
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
        }
        refreshShadow()
    }

    /// After a search, hand the keyboard back to the app the user was in.
    private func releaseKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// The window's shadow follows its visible shape; recompute it once the content has settled.
    private func refreshShadow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.panel.invalidateShadow() }
    }

    // MARK: - Dragging

    /// Called continuously while the round button is dragged: it follows the mouse.
    func dragChanged() {
        let mouse = NSEvent.mouseLocation
        if !dragging {
            collapseWork?.cancel()
            collapseWork = nil
            shrinkWork?.cancel()
            hideToast()
            dragOffset = CGPoint(x: mouse.x - circleRect.minX, y: mouse.y - circleRect.minY)
            dragging = true
            expanded = false
            windowExpanded = false
            if !store.query.isEmpty { store.query = "" }
        }
        circleRect.origin = NSPoint(x: mouse.x - dragOffset.x, y: mouse.y - dragOffset.y)
        panel.setFrame(circleRect, display: true)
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
        refreshShadow()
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
        circleRect = NSRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)
        let right = cx > visible.midX
        if right != alignRight { alignRight = right }

        guard windowExpanded else {
            panel.setFrame(circleRect, display: true)
            return
        }

        // The list: above the button when it fits there (or there's more room), else below.
        let rows = Metrics.rowsHeight(store.groups.map { $0.sessions.count })
        let cards = CGFloat((store.firstWaiting != nil ? 1 : 0) + (store.desktopNeedsPermission ? 1 : 0))
            * (Metrics.cardTop + Metrics.card)
        let fixed = Metrics.padding * 2 + Metrics.header + Metrics.search + cards
        let wanted = min(fixed + rows, Metrics.maxListHeight)
        let spaceAbove = visible.maxY - inset - circleRect.maxY - Metrics.gap
        let spaceBelow = circleRect.minY - Metrics.gap - (visible.minY + inset)
        let above = spaceAbove >= wanted || spaceAbove >= spaceBelow
        if above != listAbove { listAbove = above }
        let height = max(min(wanted, above ? spaceAbove : spaceBelow), fixed + Metrics.row)
        let scroll = height - fixed
        if scroll != scrollHeight { scrollHeight = scroll }

        let listRect = NSRect(
            x: right ? circleRect.maxX - Metrics.listWidth : circleRect.minX,
            y: above ? circleRect.maxY + Metrics.gap : circleRect.minY - Metrics.gap - height,
            width: Metrics.listWidth,
            height: height
        )
        let frame = circleRect.union(listRect)
        if frame != panel.frame {
            panel.setFrame(frame, display: true)
            refreshShadow()
        }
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
    static let maxListHeight: CGFloat = 640
    static let padding: CGFloat = 12
    static let header: CGFloat = 52
    static let search: CGFloat = 40
    static let groupLabel: CGFloat = 28
    static let row: CGFloat = 54
    static let rowSpacing: CGFloat = 4
    static let cardTop: CGFloat = 10
    static let card: CGFloat = 56
    static let toast: CGFloat = 58
    static let toastWidth: CGFloat = 320

    /// Height of the sessions, given how many each group has.
    static func rowsHeight(_ groups: [Int]) -> CGFloat {
        if groups.isEmpty { return row } // the empty state takes one row
        return groups.reduce(0) { $0 + groupLabel + CGFloat($1) * row + CGFloat(max($1 - 1, 0)) * rowSpacing }
    }
}

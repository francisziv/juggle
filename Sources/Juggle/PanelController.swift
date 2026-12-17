import AppKit
import SwiftUI

/// Borderless floating panel that never steals focus and shows on every Space.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Hosting view that reports mouse enter/exit even though the panel is never key.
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

final class PanelController: ObservableObject {
    @Published private(set) var expanded = false

    private let panel: FloatingPanel
    private let store: SessionStore
    private var collapseWork: DispatchWorkItem?

    // Which screen the panel lives on, and how high on it. Saved, so it stays put
    // no matter which screen you're working on, and survives restarts.
    private var screenID: UInt32? {
        get { UserDefaults.standard.object(forKey: "screenID") as? UInt32 }
        set { UserDefaults.standard.set(newValue, forKey: "screenID") }
    }
    private var yFraction: CGFloat {
        get { (UserDefaults.standard.object(forKey: "yFraction") as? Double).map { CGFloat($0) } ?? 0.5 }
        set { UserDefaults.standard.set(Double(newValue), forKey: "yFraction") }
    }
    private var dragging = false
    private var dragOffset = CGPoint.zero

    init(store: SessionStore) {
        self.store = store
        panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: Metrics.collapsedWidth, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false

        let host = HoverHostingView(rootView: SidebarView(store: store, controller: self))
        host.sizingOptions = [] // let the window be narrower than the content (the rest stays hidden)
        host.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        panel.contentView = host

        store.onChange = { [weak self] in
            DispatchQueue.main.async { self?.layout(animate: true) }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.layout(animate: false) }

        layout(animate: false)
        panel.orderFrontRegardless()
    }

    func toggle() { setExpanded(!expanded) }

    /// Hide the whole panel, or bring it back (keyboard shortcut and right-click menu).
    func toggleVisibility() {
        if panel.isVisible { panel.orderOut(nil) } else { show() }
    }

    func show() {
        layout(animate: false)
        panel.orderFrontRegardless()
    }

    private func hoverChanged(_ inside: Bool) {
        if dragging { return }
        collapseWork?.cancel()
        if inside {
            setExpanded(true)
        } else {
            // Small delay so the panel doesn't flicker when the mouse brushes the edge.
            let work = DispatchWorkItem { [weak self] in self?.setExpanded(false) }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func setExpanded(_ value: Bool) {
        guard value != expanded else { return }
        expanded = value
        layout(animate: true)
    }

    // MARK: - Dragging between screens

    /// Called continuously while the header is dragged: the panel follows the mouse.
    func dragChanged() {
        let mouse = NSEvent.mouseLocation
        if !dragging {
            dragging = true
            collapseWork?.cancel()
            dragOffset = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        }
        panel.setFrameOrigin(NSPoint(x: mouse.x - dragOffset.x, y: mouse.y - dragOffset.y))
    }

    /// On release: the panel docks to the right edge of the screen it was dropped on, at that height.
    func dragEnded() {
        guard dragging else { return }
        dragging = false
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? currentScreen
        if let screen {
            screenID = Self.id(of: screen)
            let visible = screen.visibleFrame
            let f = (panel.frame.midY - visible.minY) / max(visible.height, 1)
            yFraction = min(max(f, 0.1), 0.9)
        }
        layout(animate: true)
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

    private func layout(animate: Bool) {
        if dragging { return }
        guard let screen = currentScreen else { return }
        if screenID == nil { screenID = Self.id(of: screen) }
        let visible = screen.visibleFrame
        // Same panel, same height: only its left edge moves. Collapsed shows the 62px strip of
        // status circles; expanded slides the full panel into view. Always flush to the right edge.
        let width = expanded ? Metrics.expandedWidth : Metrics.collapsedWidth
        let fullHeight = Metrics.height(
            rows: store.sessions.count,
            cards: (store.firstWaiting != nil ? 1 : 0) + (store.desktopNeedsPermission ? 1 : 0)
        )
        let height = min(fullHeight, visible.height - 16)
        let centerY = visible.minY + visible.height * yFraction
        let y = min(max(centerY - height / 2, visible.minY), visible.maxY - height)
        let frame = NSRect(
            x: visible.maxX - width,
            y: y,
            width: width,
            height: height
        )
        if animate {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }
}

/// Fixed sizes shared by the panel and the SwiftUI views, so the window always fits its content.
enum Metrics {
    static let collapsedWidth: CGFloat = 62
    static let expandedWidth: CGFloat = 360
    static let padding: CGFloat = 12
    static let header: CGFloat = 52
    static let sectionLabel: CGFloat = 22
    static let row: CGFloat = 54
    static let rowSpacing: CGFloat = 4
    static let cardTop: CGFloat = 10
    static let card: CGFloat = 56

    static func height(rows: Int, cards: Int) -> CGFloat {
        let shownRows = max(rows, 1) // the empty state takes one row
        var h = padding * 2 + header + sectionLabel
        h += CGFloat(shownRows) * row + CGFloat(shownRows - 1) * rowSpacing
        h += CGFloat(cards) * (cardTop + card)
        return h
    }
}

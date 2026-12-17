import AppKit
import SwiftUI

/// A quiet one-line pill: no violet, no sound, gone after a moment. ⌃⌥N with nothing waiting says
/// "Nothing needs you" with it.
struct QuietPill: View {
    let text: String

    var body: some View {
        Self.label(text).modifier(Surface(shape: Capsule(), shadow: (0.3, 8, 3)))
    }

    /// The pill without its surface (the pictures draw the glass themselves).
    static func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .ink(.quiet)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: height)
            .fixedSize()
    }

    static let height: CGFloat = 32
}

/// The window the quiet pill shows in, beside the widget. The mouse goes through it.
final class QuietNotice {
    /// How long the pill stays.
    static let time: TimeInterval = 1.5
    /// Room around the pill, inside its window, for its shadow.
    private static let room: CGFloat = 18

    private let panel: FloatingPanel
    private let host: NSHostingView<QuietPill>
    private var generation = 0

    init() {
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // (the pill draws its own)
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        host = NSHostingView(rootView: QuietPill(text: ""))
        host.sizingOptions = []
        panel.contentView = host
    }

    /// What the pill needs (its window leaves its own size alone: see `sizingOptions`).
    static func measure(_ host: NSHostingView<QuietPill>) -> NSSize {
        let fitting = NSHostingController(rootView: host.rootView).sizeThatFits(in: NSSize(width: 600, height: 200))
        return NSSize(width: ceil(fitting.width), height: ceil(fitting.height))
    }

    /// Shows `text` with one end at `edge` (its right end when `onLeft`, so it grows away from the
    /// widget), its middle at the height `middle`, all in screen points.
    func show(_ text: String, edge: CGFloat, middle: CGFloat, onLeft: Bool) {
        generation += 1
        let current = generation
        host.rootView = QuietPill(text: text)
        let pill = Self.measure(host)
        let size = NSSize(width: pill.width + 2 * Self.room, height: QuietPill.height + 2 * Self.room)
        let x = onLeft ? edge - pill.width - Self.room : edge - Self.room
        panel.setFrame(NSRect(x: x.rounded(), y: (middle - size.height / 2).rounded(), width: size.width, height: size.height),
                       display: true)
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        // (Seen or not, it is said: VoiceOver reads it out.)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time) { [weak self] in
            guard let self, self.generation == current else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; self.panel.animator().alphaValue = 0 }, completionHandler: { [weak self] in
                guard let self, self.generation == current else { return }
                self.panel.orderOut(nil)
            })
        }
    }
}

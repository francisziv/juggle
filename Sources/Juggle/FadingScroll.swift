import AppKit
import SwiftUI

/// A scrolling area whose content fades out at an edge while there is more to scroll that way,
/// and ends cleanly at an edge it has reached.
struct FadingScroll<Content: View>: View {
    let height: CGFloat
    /// How wide the column of icons at its left is.
    var iconColumn: CGFloat = 0
    /// A row to bring into view (by its id): scrolled just enough to show it whole. The keyboard asks.
    var reveal: ListKeyboard.Reveal?
    @ViewBuilder var content: () -> Content
    /// How strong the fade is at each edge. Kept in an object this view does not watch, so that scrolling
    /// draws the mask again and not every row.
    @State private var fade = FadeStrength()
    @Environment(\.stripClosed) private var closed

    /// How far from an edge the fade reaches.
    private static var reach: CGFloat { 24 }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                content()
                    // Closed to a strip, the list is at its top: the icons that show are the first ones,
                    // which is where pop-ups and the "needs you" card take them to be. (The watcher rolls
                    // it back as the list closes.)
                    .background(ScrollWatcher(reach: Self.reach, atTop: closed) { [fade] in if fade.edges != $0 { fade.edges = $0 } })
            }
            .onChange(of: reveal) { show($0, with: scroller) }
            // (The list may be built after the keyboard asked: the round widget's list opens then.)
            .onAppear { show(reveal, with: scroller) }
        }
        .frame(height: height)
        // The fade thins the content itself out towards the edge (so it works on any surface behind it).
        // Over the icons it is only as deep as the air under a row, so an icon at rest is never dimmed
        // (a dimmer icon would read as another state); the text beside them thins out over more.
        .mask { FadeMask(fade: fade, iconColumn: iconColumn, reach: Self.reach) }
    }

    private func show(_ reveal: ListKeyboard.Reveal?, with scroller: ScrollViewProxy) {
        guard let reveal else { return }
        if reveal.animated, !PanelController.reduceMotion {
            withAnimation(PanelController.stripMotion) { scroller.scrollTo(reveal.id) }
        } else {
            scroller.scrollTo(reveal.id)
        }
    }
}

final class FadeStrength: ObservableObject {
    @Published var edges = ScrollEdges()
}

private struct FadeMask: View {
    @ObservedObject var fade: FadeStrength
    let iconColumn: CGFloat
    let reach: CGFloat

    var body: some View {
        let edges = fade.edges
        HStack(spacing: 0) {
            column(edges, reach: (Metrics.row - Metrics.symbol) / 2).frame(width: iconColumn)
            column(edges, reach: reach)
        }
    }

    private func column(_ edges: ScrollEdges, reach: CGFloat) -> some View {
        VStack(spacing: 0) {
            thinning(by: edges.above, over: reach, from: .top, to: .bottom)
            Color.black
            thinning(by: edges.below, over: reach, from: .bottom, to: .top)
        }
    }

    private func thinning(by strength: Double, over reach: CGFloat, from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(1 - 0.86 * strength), location: 0),
                .init(color: .black.opacity(1 - 0.5 * strength), location: 0.35),
                .init(color: .black, location: 1),
            ],
            startPoint: start, endPoint: end
        )
        .frame(height: reach)
    }
}

/// How strongly each edge of a scrolling area is faded, 0…1.
struct ScrollEdges: Equatable {
    var above: Double = 0
    var below: Double = 0
}

/// Sits inside a scroll view's content and reports how much is hidden above and below, as a strength
/// that grows over the first `reach` points scrolled away from an edge. It asks the scroll view
/// itself, which is the one place that always knows.
struct ScrollWatcher: NSViewRepresentable {
    let reach: CGFloat
    /// The content is to be at its top: when this turns true, it is rolled back there.
    var atTop = false
    let onChange: (ScrollEdges) -> Void

    func makeNSView(context: Context) -> WatcherView {
        let view = WatcherView()
        view.reach = reach
        view.onChange = onChange
        view.atTop = atTop
        return view
    }

    func updateNSView(_ view: WatcherView, context: Context) {
        view.onChange = onChange
        if atTop, !view.atTop { view.rollToTop() }
        view.atTop = atTop
        view.measureSoon() // the content may have grown or shrunk
    }

    final class WatcherView: NSView {
        var reach: CGFloat = 24
        var onChange: ((ScrollEdges) -> Void)?
        var atTop = false
        private var last: ScrollEdges?
        private var observers: [NSObjectProtocol] = []
        private var pending = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard window != nil, let scroll = enclosingScrollView else { return }
            let center = NotificationCenter.default
            scroll.contentView.postsBoundsChangedNotifications = true
            scroll.contentView.postsFrameChangedNotifications = true
            // Scrolling is read at once; a change of size after the layout pass that made it.
            observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
                self?.measure()
            })
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
                self?.measureSoon()
            })
            if let document = scroll.documentView {
                document.postsFrameChangedNotifications = true
                observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: document, queue: .main) { [weak self] _ in
                    self?.measureSoon()
                })
            }
            measureSoon()
        }

        deinit { stopObserving() }

        /// Scrolls the content back to its top, in the time the list takes to close.
        func rollToTop() {
            guard let scroll = enclosingScrollView, scroll.contentView.bounds.origin.y != 0 else { return }
            let clip = scroll.contentView
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                clip.setBoundsOrigin(.zero)
                scroll.reflectScrolledClipView(clip)
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                clip.animator().setBoundsOrigin(.zero)
            }
            // Whatever became of the movement (none runs while the display sleeps, and one that ran can
            // leave the content a fraction of a point to the side), the closed strip is exactly at its
            // top once the closing is over.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self, self.atTop else { return }
                if clip.bounds.origin != .zero { clip.setBoundsOrigin(.zero) }
                scroll.reflectScrolledClipView(clip)
            }
        }

        private func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        /// This view is as large as the scrolling content, so its own size changing means the content's did.
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            measureSoon()
        }

        /// After the current layout pass: sizes are final then, and SwiftUI state may be changed.
        /// And twice more a little later: a list that is growing, shrinking or being resized with its
        /// window settles over a few passes, and not every one of them is announced.
        func measureSoon() {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.async { [weak self] in
                self?.pending = false
                self?.measure()
            }
            settle += 1
            let current = settle
            for delay in [0.12, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.settle == current || delay > 0.3 else { return }
                    self.measure()
                }
            }
        }
        private var settle = 0

        private func measure() {
            guard let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            let visible = scroll.contentView.bounds, all = document.frame
            let before = visible.minY - all.minY, after = all.maxY - visible.maxY
            let flipped = document.isFlipped
            let edges = ScrollEdges(above: strength(flipped ? before : after), below: strength(flipped ? after : before))
            guard edges != last else { return }
            last = edges
            onChange?(edges)
        }

        /// Rounded to steps, so the list is redrawn only while the fade changes, not for every scrolled point.
        private func strength(_ hidden: CGFloat) -> Double {
            let raw = min(max(Double(hidden / reach), 0), 1)
            return (raw * 20).rounded() / 20
        }
    }
}

import AppKit
import SwiftUI

enum Theme {
    static let panel = Color(hex: 0x17141F)
    static let raised = Color(hex: 0x262033)
    static let card = Color(hex: 0x241E33)
    static let chip = Color(hex: 0x2C2540)
    static let ring = Color(hex: 0x3A3350)
    static let violet = Color(hex: 0x7C5CFF)
    static let violetLight = Color(hex: 0x9D85FF)
    static let violetText = Color(hex: 0xB9A8FF)
    static let secondary = Color(hex: 0xA59FB8)
    static let chipText = Color(hex: 0xD8D2EA)
    /// Claude's orange.
    static let claude = Color(hex: 0xD97757)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// The list's own window, larger than the list by the room the list's shadow needs. With the round
/// button, the list's views exist only around the time it is open. In side strip mode they always do:
/// the strip is the list with all but its icons covered.
struct ListWindowView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        ZStack {
            if controller.listMounted { SessionList(store: store, controller: controller) }
        }
        .padding(Metrics.shadowRoom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The round button: drag it anywhere, hover it to open the list.
/// It juggles one ball per working session and counts the sessions that changed unseen.
struct WidgetButton: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController
    @State private var pulse = false

    private static let markSize: CGFloat = 46

    var body: some View {
        let needsYou = store.waitingCount > 0
        ZStack {
            // The disc: a touch lighter at the top, so it reads as a lit surface and not a flat hole.
            Circle().fill(Theme.panel)
            Circle().fill(LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center))
            // The ring carries the mark's two colours the other way round (orange on the left, where the
            // path is violet), so the two answer each other. It is quiet at rest and turns solid violet,
            // pulsing, while a session needs you.
            Circle()
                .strokeBorder(
                    LinearGradient(colors: [Theme.claude, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: JuggleMark.lineWidth(for: Self.markSize) // as thick as the path it surrounds
                )
                .opacity(needsYou ? 0 : 0.42)
            Circle().strokeBorder(Theme.violet, lineWidth: JuggleMark.lineWidth(for: Self.markSize))
                .opacity(needsYou ? (pulse ? 0.35 : 1) : 0)
                .animation(needsYou ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: pulse)
            JuggleMark(working: store.thinkingCount)
                .frame(width: Self.markSize, height: Self.markSize)
        }
        .frame(width: Metrics.circle, height: Metrics.circle)
        // On the rim, top right, and reaching past it: clear of the mark, which it used to sit on.
        .overlay(alignment: .topTrailing) {
            if store.unseenCount > 0 {
                CountBadge(count: store.unseenCount)
                    .offset(x: 6, y: -6)
                    .help("\(store.unseenCount) changed since you last looked")
            }
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in controller.dragChanged() }
                .onEnded { _ in controller.dragEnded() }
                .exclusively(before: TapGesture().onEnded { controller.toggle() })
        )
        .onAppear { pulse = true }
        .contextMenu { WidgetMenu(store: store, controller: controller) }
        .padding(Metrics.badgeRoom)
    }
}

/// How many sessions changed without the user going to them.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(Theme.claude))
            // A dark gap all round, so it reads as its own thing and not as part of what is behind it.
            .padding(2)
            .background(Capsule().fill(Theme.panel))
            .fixedSize()
    }
}

struct WidgetMenu: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        Button("Clear finished sessions") { store.clearDone() }
        Button("Hide widget (⌃⌥J)") { controller.toggleVisibility() }
        Toggle("Keep the list open", isOn: $controller.keepListOpen)
        Toggle("Group by account", isOn: $store.grouped)
        Button(controller.style == .strip ? "Show as a round button" : "Show as a side strip") {
            controller.style = controller.style == .strip ? .button : .strip
        }
        Toggle("Watch Claude desktop chats (beta)", isOn: $store.watchDesktop)
        Button("Save Claude app debug snapshot") { store.saveDesktopDebugSnapshot() }
        Divider()
        Button("Quit Juggle") { NSApp.terminate(nil) }
    }
}

/// The open list: every session of the last 24 hours, as one list or grouped by where it lives and by account.
struct SessionList: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        let groups = store.groups
        // Side strip, closed: the same list, of which only the column of icons (on its left) is
        // uncovered. On the screen's right edge the list is pushed over to put that column at the edge,
        // and slides out from there as it opens: the icons travel sideways, each in its own row.
        let compact = controller.compact
        let tuck = compact && controller.alignRight ? Metrics.listWidth - Metrics.strip - 2 * Metrics.stripLead : 0
        let shape = ListShape(
            lead: compact ? tuck + Metrics.stripLead : 0,
            width: compact ? Metrics.strip : Metrics.listWidth,
            radius: compact ? 16 : 22
        )
        // Rows run to the list's bottom edge (the last one has a little air under it), unless a card
        // stands below them.
        let hasCards = store.firstWaiting != nil || store.desktopNeedsPermission
        let tail = hasCards ? 0 : Metrics.bottom
        VStack(alignment: .leading, spacing: 0) {
            header
            SearchBox(query: $store.query, bare: compact)
                .padding(.horizontal, Metrics.gutter)
                .frame(height: Metrics.search, alignment: .top)

            FadingScroll(height: controller.scrollHeight) {
                VStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        // The list keeps its height while you search, so an empty result shows in place.
                        VStack(spacing: 6) {
                            if !store.query.isEmpty {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18, weight: .medium))
                            }
                            Text(store.query.isEmpty ? "No sessions in the last 24 hours" : "No results found")
                                .font(.system(size: 12))
                        }
                        .foregroundColor(Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: controller.scrollHeight - tail,
                               maxHeight: controller.scrollHeight - tail)
                    }
                    ForEach(groups) { group in
                        let folded = store.isFolded(group.label)
                        if !group.headed {
                            // Pinned rows are simply first, and so is a list without groups: no header,
                            // only a little air above.
                            Color.clear.frame(height: Metrics.pinnedTop)
                        } else {
                            GroupHeader(group: group, folded: folded, bare: compact) { store.toggleFold(group.label) }
                        }
                        VStack(spacing: Metrics.rowSpacing) {
                            ForEach(folded ? [] : group.sessions) { session in
                                SessionRow(session: session, compact: compact, loose: !group.headed,
                                           action: { store.jump(to: session) },
                                           onPin: { store.togglePin(session.id) },
                                           onClose: { store.remove(session.id) })
                                .contextMenu {
                                    Button(session.pinned ? "Unpin" : "Pin to top") { store.togglePin(session.id) }
                                    Button("Remove from list") { store.remove(session.id) }
                                    WidgetMenu(store: store, controller: controller)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, tail)
            }

            if let waiting = store.firstWaiting {
                WaitingCard(session: waiting, count: store.waitingCount, bare: compact) {
                    store.jump(to: waiting)
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, Metrics.cardTop)
            }

            if store.desktopNeedsPermission {
                PermissionCard(bare: compact) { store.requestDesktopPermission() }
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.top, Metrics.cardTop)
            }
        }
        .padding(.bottom, hasCards ? Metrics.bottom : 0)
        .frame(width: Metrics.listWidth)
        .offset(x: tuck)
        .allowsHitTesting(!compact) // the strip only shows; it opens before anything in it can be clicked
        .background(Theme.panel)
        .clipShape(shape)
        .overlay(shape.strokeBorder(compact && store.waitingCount > 0 ? Theme.violet : Theme.ring.opacity(0.7), lineWidth: 1))
        // The shadow comes from this plain shape, not from the list's content, so it is cheap to animate.
        .background(
            shape
                .fill(Theme.panel)
                .shadow(color: .black.opacity(compact ? 0.3 : 0.38), radius: compact ? 9 : 16, x: 0, y: compact ? 4 : 8)
        )
        .contextMenu { WidgetMenu(store: store, controller: controller) }
    }

    /// The mark and the name. It is also the handle the open list is moved by.
    private var header: some View {
        HStack(spacing: Metrics.symbolGap) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.raised)
                .frame(width: Metrics.symbol, height: Metrics.symbol)
                .overlay(JuggleMark(working: store.thinkingCount).frame(width: 30, height: 30))
            Text("Juggle")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
            Spacer(minLength: 0)
            if store.unseenCount > 0 {
                Text("\(store.unseenCount) unseen")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.claude))
            }
            Grip()
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, Metrics.margin)
        .frame(height: Metrics.header, alignment: .top)
        // The whole header is the handle the open list is moved by; the grip says so.
        .overlay(DragHandle(onDrag: { controller.listDragChanged() }, onEnd: { controller.listDragEnded() })
            .help("Drag to move Juggle"))
    }
}

/// Six dots: the sign for "drag me".
struct Grip: View {
    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 3) {
                    Circle().frame(width: 3, height: 3)
                    Circle().frame(width: 3, height: 3)
                }
            }
        }
        .foregroundColor(Theme.secondary)
        .frame(width: 20, height: Metrics.symbol)
    }
}

/// An area that is dragged with the mouse: it reports every movement while the button is held, and the
/// release. A plain AppKit view, because it must keep getting the mouse while its window moves under it.
struct DragHandle: NSViewRepresentable {
    let onDrag: () -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> Area { Area() }

    func updateNSView(_ view: Area, context: Context) {
        view.onDrag = onDrag
        view.onEnd = onEnd
    }

    final class Area: NSView {
        var onDrag: (() -> Void)?
        var onEnd: (() -> Void)?
        private var moved = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) { moved = false }
        override func mouseDragged(with event: NSEvent) {
            moved = true
            onDrag?()
        }
        override func mouseUp(with event: NSEvent) {
            if moved { onEnd?() }
            moved = false
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}

/// The part of the list that shows: all of it, or (side strip, closed) only the column of icons.
/// `lead` is how far in from the left edge it begins.
struct ListShape: InsettableShape {
    var lead: CGFloat
    var width: CGFloat
    var radius: CGFloat
    var inset: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(lead, width), radius) }
        set {
            lead = newValue.first.first
            width = newValue.first.second
            radius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let part = CGRect(x: rect.minX + lead, y: rect.minY, width: width, height: rect.height).insetBy(dx: inset, dy: inset)
        return RoundedRectangle(cornerRadius: max(radius - inset, 0), style: .continuous).path(in: part)
    }

    func inset(by amount: CGFloat) -> ListShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// A group's header: its name, and a click folds the group away or opens it again.
/// While folded, it says what is going on inside: how many need you, are working, changed unseen.
struct GroupHeader: View {
    let group: SessionGroup
    let folded: Bool
    /// Only the arrow will show (side strip, closed).
    var bare = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            // The arrow in the icons' column, the name in line with the sessions' titles.
            HStack(spacing: Metrics.symbolGap) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(folded ? 0 : 90))
                    .animation(.easeOut(duration: 0.15), value: folded)
                    .frame(width: Metrics.symbol)
                Text(group.label)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .opacity(bare ? 0 : 1)
                Spacer(minLength: 6)
                if folded {
                    if group.waiting > 0 {
                        chip("\(group.waiting) need\(group.waiting == 1 ? "s" : "") you", text: .white, fill: Theme.violet)
                    }
                    if group.thinking > 0 {
                        chip("\(group.thinking) working", text: Theme.claude, fill: Theme.raised)
                    }
                    if group.unseen > 0 {
                        chip("\(group.unseen) unseen", text: .white, fill: Theme.claude)
                    }
                    chip("\(group.sessions.count)", text: Theme.chipText, fill: Theme.raised)
                }
            }
            .foregroundColor(hovering ? Theme.chipText : Theme.secondary)
            .padding(.horizontal, Metrics.inner)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, minHeight: Metrics.groupLabel, maxHeight: Metrics.groupLabel, alignment: .bottomLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(folded ? "Show these sessions" : "Fold this group")
    }

    private func chip(_ label: String, text: Color, fill: Color) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(Capsule().fill(fill))
    }
}

/// A scrolling area whose content fades out at an edge while there is more to scroll that way,
/// and ends cleanly at an edge it has reached.
struct FadingScroll<Content: View>: View {
    let height: CGFloat
    @ViewBuilder var content: () -> Content
    @State private var edges = ScrollEdges()

    /// How far from an edge the fade reaches.
    private static var reach: CGFloat { 36 }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content()
                .background(ScrollWatcher(reach: Self.reach) { edges = $0 })
        }
        .frame(height: height)
        // The fade is the list's own background colour laid over the edge, which the mouse passes through.
        .overlay(alignment: .top) { cover(from: .top, to: .bottom).opacity(edges.above) }
        .overlay(alignment: .bottom) { cover(from: .bottom, to: .top).opacity(edges.below) }
    }

    private func cover(from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(
            stops: [
                .init(color: Theme.panel, location: 0),
                .init(color: Theme.panel.opacity(0.72), location: 0.3),
                .init(color: Theme.panel.opacity(0), location: 1),
            ],
            startPoint: start, endPoint: end
        )
        .frame(height: Self.reach)
        .allowsHitTesting(false)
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
    let onChange: (ScrollEdges) -> Void

    func makeNSView(context: Context) -> WatcherView {
        let view = WatcherView()
        view.reach = reach
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: WatcherView, context: Context) {
        view.onChange = onChange
        view.measureSoon() // the content may have grown or shrunk
    }

    final class WatcherView: NSView {
        var reach: CGFloat = 36
        var onChange: ((ScrollEdges) -> Void)?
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
            for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
                observers.append(center.addObserver(forName: name, object: scroll.contentView, queue: .main) { [weak self] _ in
                    self?.measure()
                })
            }
            if let document = scroll.documentView {
                document.postsFrameChangedNotifications = true
                observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: document, queue: .main) { [weak self] _ in
                    self?.measure()
                })
            }
            measureSoon()
        }

        deinit { stopObserving() }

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

/// Filters the list as you type. Esc clears it.
struct SearchBox: View {
    @Binding var query: String
    /// Only the magnifier will show (side strip, closed): no plate behind it.
    var bare = false

    var body: some View {
        HStack(spacing: Metrics.symbolGap) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.secondary)
                .frame(width: Metrics.symbol)
            TextField("Search sessions", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .onExitCommand { query = "" }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.secondary)
                }
                .buttonStyle(.plain)
                .frame(width: 24)
                .help("Clear search")
            }
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.searchField)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised).opacity(bare ? 0 : 1))
    }
}

/// The Juggle mark: balls on the figure-eight path of a juggler's cascade.
/// While sessions are working, one ball per working session travels along it.
/// When nothing is working, there are no balls: only the path.
///
/// It is on screen all day, so the balls are kept calm: soft colours, slow movement, no hard edges.
struct JuggleMark: View {
    /// How many sessions are working right now.
    var working: Int

    /// Thickness of the path when the mark is drawn this wide.
    static func lineWidth(for width: CGFloat) -> CGFloat { max(width * 0.05, 1.3) }

    /// Each ball has its own colour and size, so they read as different things in the air.
    /// It also has its own pace, so the balls keep changing places and never settle into one fixed figure.
    private static let balls: [(light: UInt32, base: UInt32, size: CGFloat, pace: Double)] = [
        (0xFFFFFF, 0xDCD3FF, 1.00, 1.00), // pearl
        (0xFFD2BF, 0xE8916F, 0.80, 0.87), // peach
        (0xCFC3FF, 0x8E75F5, 0.90, 1.13), // violet
        (0xBFEFE2, 0x6FC7AE, 0.70, 0.93), // mint
        (0xFFC9DE, 0xE07FA6, 0.84, 1.07), // rose
        (0xC6DBFF, 0x7C9FF2, 0.74, 0.81), // sky
        (0xFFE9B8, 0xE3B45C, 0.66, 1.19), // amber
        (0xE4E0F2, 0xA59FB8, 0.78, 0.97), // silver
    ]

    var body: some View {
        let active = working > 0
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !active)) { timeline in
            Canvas { context, size in
                let w = size.width, h = size.height
                let reach = w * 0.37
                // A lemniscate, a little taller than the classic one so the loops read at small sizes.
                func point(_ u: Double) -> CGPoint {
                    let s = sin(u), c = cos(u), d = 1 + s * s
                    return CGPoint(x: w / 2 + reach * c / d, y: h / 2 + reach * 1.7 * s * c / d)
                }
                var track = Path()
                for i in 0...96 {
                    let p = point(Double(i) / 96 * 2 * .pi)
                    if i == 0 { track.move(to: p) } else { track.addLine(to: p) }
                }
                track.closeSubpath()
                context.stroke(
                    track,
                    with: .linearGradient(Gradient(colors: [Theme.violet, Theme.claude]),
                                          startPoint: CGPoint(x: 0, y: h / 2), endPoint: CGPoint(x: w, y: h / 2)),
                    style: StrokeStyle(lineWidth: Self.lineWidth(for: w), lineCap: .round, lineJoin: .round)
                )

                // Up to 8 balls are drawn; past that they would be too small to count anyway.
                let count = min(working, Self.balls.count)
                // Balls get smaller as they get more numerous, so they don't crowd the path.
                let unit = w * (count <= 3 ? 0.085 : max(0.055, 0.3 / CGFloat(count)))
                let time = timeline.date.timeIntervalSinceReferenceDate * 0.85

                func draw(_ index: Int, at u: Double, scale: CGFloat, opacity: Double) {
                    let ball = Self.balls[index]
                    // Like a thrown ball, it is a touch bigger at the top of each loop (nearer to you).
                    let lift = 1 + 0.12 * CGFloat(abs(sin(u)))
                    let r = unit * ball.size * scale * lift
                    let p = point(u)
                    let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                    var layer = context
                    layer.opacity = opacity
                    layer.fill(Path(ellipseIn: rect), with: .radialGradient(
                        Gradient(colors: [Color(hex: ball.light), Color(hex: ball.base)]),
                        center: CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.35), startRadius: 0, endRadius: r * 1.5
                    ))
                }

                for i in 0..<count {
                    // Starting places are uneven on purpose (the golden angle): evenly spaced balls
                    // mirror each other and all reach the middle at the same moment.
                    let start = Double(i) * 2.39996
                    let pace = Self.balls[i].pace
                    // Like a thrown ball: it hangs at the top of each loop and falls fast through the bottom.
                    func position(_ t: Double) -> Double {
                        let v = t * pace + start
                        return v - 0.3 * cos(2 * v)
                    }
                    // A short fading tail, so the movement reads as a glide and not as steps.
                    for step in stride(from: 4, through: 1, by: -1) {
                        draw(i, at: position(time - Double(step) * 0.07),
                             scale: 1 - CGFloat(step) * 0.13, opacity: 0.16 - Double(step) * 0.03)
                    }
                    draw(i, at: position(time), scale: 1, opacity: 1)
                }
            }
        }
    }
}

/// The "Claude is working" mark: a burst of rays that ripples and slowly turns, in Claude's orange.
/// Drawn here (not Anthropic's artwork), after the spinner Claude shows while it thinks.
struct ClaudeSpark: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2
                let rays = 10
                for i in 0..<rays {
                    let angle = Double(i) / Double(rays) * 2 * .pi + t * 0.6
                    // A wave runs around the rays, so they stretch and shrink one after another.
                    let wave = 0.5 + 0.5 * sin(t * 5 - Double(i) * 1.26)
                    let length = radius * (0.5 + 0.5 * wave)
                    var ray = Path()
                    ray.move(to: CGPoint(x: center.x + cos(angle) * radius * 0.14, y: center.y + sin(angle) * radius * 0.14))
                    ray.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
                    context.stroke(ray, with: .color(Theme.claude),
                                   style: StrokeStyle(lineWidth: radius * 0.24, lineCap: .round))
                }
            }
        }
    }
}

struct SessionRow: View {
    let session: Session
    /// Only the icon will show (side strip, closed): no background, and the "unseen" dot on the icon.
    var compact = false
    /// Under no group header (pinned, or the list has no groups): the row says where the session lives.
    var loose = false
    let action: () -> Void
    let onPin: () -> Void
    let onClose: () -> Void
    @State private var hovering = false
    @State private var hoveringClose = false
    @State private var hoveringPin = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: Metrics.symbolGap) {
                    StatusDot(status: session.status, size: Metrics.symbol)
                        .id(session.status) // restart the animation when the status changes
                        // In the strip, where the row's end is out of sight, the "unseen" dot sits here.
                        .overlay(alignment: .topTrailing) {
                            Circle().fill(Theme.claude)
                                .frame(width: 8, height: 8)
                                .padding(1.5)
                                .background(Circle().fill(Theme.panel))
                                .offset(x: 2, y: -2)
                                .opacity(compact && session.unseen ? 1 : 0)
                        }
                    // Under no group header, the row's own line says where the session lives.
                    SessionText(session: session, origin: loose ? session.originLabel : nil)
                        .help(loose ? session.groupLabel : "")
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // One place at the end of the row. At rest: the "unseen" dot, or the pin of a pinned session.
            // While the mouse is on the row: the pin and remove buttons. All end on the list's right margin.
            ZStack(alignment: .trailing) {
                Group {
                    if session.unseen {
                        Circle()
                            .fill(Theme.claude)
                            .frame(width: 8, height: 8)
                            .help("Changed since you last went to it")
                    } else if session.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Theme.secondary)
                    }
                }
                .opacity(hovering ? 0 : 1)
                HStack(spacing: 0) {
                    Button(action: onPin) {
                        Image(systemName: session.pinned ? "pin.slash" : "pin")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(hoveringPin ? .white : Theme.secondary)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(hoveringPin ? Theme.ring : Color.clear))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringPin = $0 }
                    .help(session.pinned ? "Unpin" : "Pin to top")
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(hoveringClose ? .white : Theme.secondary)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(hoveringClose ? Theme.ring : Color.clear))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringClose = $0 }
                    .help("Remove from list")
                }
                .opacity(hovering ? 1 : 0) // only while the mouse is on the row
            }
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.row)
        .background(background.opacity(compact ? 0 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onHover { hovering = $0 }
        .help(session.project.isEmpty ? session.title : "\(session.title) · \(session.project)")
    }

    @ViewBuilder private var background: some View {
        if session.status == .waiting {
            LinearGradient(
                colors: [Theme.violet.opacity(0.32), Theme.violet.opacity(0.12)],
                startPoint: .leading, endPoint: .trailing
            )
        } else if hovering {
            Theme.raised
        } else {
            Color.clear
        }
    }
}

/// A session's title, and under it its status, how long ago, and its project folder.
struct SessionText: View {
    let session: Session
    var extra: String? = nil
    /// Where the session lives ("CLI · you@work.com"), for rows shown outside a group.
    var origin: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.title)
                .font(.system(size: 13, weight: session.unseen ? .bold : .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                // Where it lives comes before the project, which is left out when both do not fit.
                ViewThatFits(in: .horizontal) {
                    line(subtitle(at: ctx.date, project: true))
                    line(subtitle(at: ctx.date, project: origin?.isEmpty ?? true))
                }
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(statusColor)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func subtitle(at date: Date, project: Bool) -> String {
        var parts = [extra ?? session.status.label, session.elapsed(at: date)]
        if let origin, !origin.isEmpty { parts.append(origin) }
        if project, !session.project.isEmpty { parts.append(session.project) }
        return parts.joined(separator: " · ")
    }

    private var statusColor: Color {
        switch session.status {
        case .thinking: return Theme.violetText
        case .waiting: return .white
        case .done: return Theme.secondary
        }
    }
}

/// One symbol per status: Claude's spinner = thinking, "?" = needs you, check = done.
struct StatusDot: View {
    let status: SessionStatus
    var size: CGFloat = 36
    @State private var animate = false

    var body: some View {
        let scale = size / 36
        ZStack {
            switch status {
            case .thinking:
                Circle().fill(Theme.raised)
                ClaudeSpark().frame(width: 20 * scale, height: 20 * scale)
            case .waiting:
                Circle()
                    .fill(Theme.violet.opacity(0.45))
                    .scaleEffect(animate ? 1.45 : 1)
                    .opacity(animate ? 0 : 1)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: animate)
                Circle().fill(Theme.violet)
                Text("?")
                    .font(.system(size: 16 * scale, weight: .bold))
                    .foregroundColor(.white)
            case .done:
                // Quiet on purpose: most of a 24-hour list is finished sessions.
                Circle().fill(Theme.raised)
                Image(systemName: "checkmark")
                    .font(.system(size: 12 * scale, weight: .bold))
                    .foregroundColor(Theme.secondary)
            }
        }
        .frame(width: size, height: size)
        .onAppear { animate = true }
    }
}

/// The pop-ups' window: beside the side strip one stands next to each session's icon; next to the
/// round button they stack.
struct ToastWindowView: View {
    @ObservedObject var model: ToastModel

    var body: some View {
        if model.beside { ToastCallouts(model: model) } else { ToastStack(model: model) }
    }
}

/// Side strip: a session that just stopped says so in a short line right beside its own icon, so the
/// eye is already on the right session.
struct ToastCallouts: View {
    @ObservedObject var model: ToastModel

    var body: some View {
        ZStack(alignment: model.onRight ? .topLeading : .topTrailing) {
            ForEach(model.items) { item in
                Callout(item: item, model: model)
                    .offset(y: (model.slots[item.id] ?? Metrics.margin + Metrics.symbol / 2) - Metrics.callout / 2)
                    // It comes out of the strip and goes back into it.
                    .transition(.offset(x: model.onRight ? -14 : 14).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.onRight ? .topLeading : .topTrailing)
        .padding(Metrics.toastRoom)
    }
}

/// One line beside the strip: the session's name and what happened. A click goes to the session.
struct Callout: View {
    let item: ToastItem
    @ObservedObject var model: ToastModel
    @State private var hovering = false

    var body: some View {
        let waiting = item.session.status == .waiting
        HStack(spacing: 8) {
            Text(item.session.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(item.text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(waiting ? Theme.violetText : Theme.secondary)
                .lineLimit(1)
                .fixedSize()
            if hovering {
                Button { model.onClose?(item) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Theme.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Metrics.callout)
        .frame(maxWidth: Metrics.toastWidth, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .background(Capsule().fill(Theme.panel).shadow(color: .black.opacity(0.32), radius: 8, x: 0, y: 3))
        .overlay(Capsule().strokeBorder(waiting ? Theme.violet : Theme.ring, lineWidth: 1))
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .onTapGesture { model.onOpen?(item) }
        .help("Go to this session")
    }
}

/// The pop-ups next to the closed widget, one per session that just stopped. They stack the way
/// toasts do on the web: the newest in front, up to two older ones peeking out behind it, smaller.
/// Putting the mouse on the stack spreads it out so each can be read, and holds them there.
struct ToastStack: View {
    @ObservedObject var model: ToastModel

    /// The curve the stack moves on: quick at first, then a long soft landing.
    static let motion = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.5)
    static let limit = 3
    static let peek: CGFloat = 12
    static let gap: CGFloat = 10

    /// Height of the stack as drawn: collapsed (front one plus what peeks out) or spread out.
    static func height(count: Int, expanded: Bool) -> CGFloat {
        let n = CGFloat(min(max(count, 1), limit))
        return expanded ? n * Metrics.toast + (n - 1) * gap : Metrics.toast + (n - 1) * peek
    }

    var body: some View {
        // Away from the button: up when the stack is above it.
        let away: CGFloat = model.above ? -1 : 1
        ZStack(alignment: model.above ? .bottom : .top) {
            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                let depth = CGFloat(min(index, Self.limit))
                ToastCard(item: item, model: model, behind: index > 0 && !model.expanded)
                    .scaleEffect(model.expanded ? 1 : 1 - 0.1 * depth, anchor: model.above ? .top : .bottom)
                    .offset(y: away * depth * (model.expanded ? Metrics.toast + Self.gap : Self.peek))
                    .opacity(index < Self.limit ? 1 : 0)
                    .zIndex(Double(100 - index))
                    // It comes from the button's side and leaves the same way.
                    .transition(.offset(y: -away * Metrics.toast * 0.9).combined(with: .opacity))
            }
        }
        .frame(width: Metrics.toastWidth,
               height: Self.height(count: model.items.count, expanded: model.expanded),
               alignment: model.above ? .bottom : .top)
        .contentShape(Rectangle()) // the gaps count too, so moving between spread-out pop-ups keeps them open
        .onHover { model.onHover?($0) }
        .padding(Metrics.toastRoom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.above ? .bottom : .top)
    }
}

/// One pop-up: the session's line. A click goes to the session; the × or a drag to the right dismisses it.
struct ToastCard: View {
    let item: ToastItem
    @ObservedObject var model: ToastModel
    /// Behind the front one: only its shape shows.
    let behind: Bool
    @State private var hovering = false
    @State private var drag: CGFloat = 0

    var body: some View {
        let session = item.session
        HStack(spacing: Metrics.symbolGap) {
            StatusDot(status: session.status, size: Metrics.symbol)
                .id(session.status)
            SessionText(session: session, extra: item.text, origin: session.originLabel)
            Spacer(minLength: 0)
            Button { model.onClose?(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .help("Dismiss")
        }
        .opacity(behind ? 0 : 1)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.25), value: behind)
        .padding(.horizontal, 13)
        .frame(width: Metrics.toastWidth, height: Metrics.toast)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(session.status == .waiting ? Theme.violet : Theme.ring, lineWidth: 1))
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.panel)
                .shadow(color: .black.opacity(0.32), radius: 9, x: 0, y: 4)
        )
        .offset(x: drag)
        .opacity(1 - Double(min(drag / 160, 0.6)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.onOpen?(item) }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { drag = max(0, $0.translation.width) }
                .onEnded { value in
                    if value.translation.width > 70 {
                        model.onClose?(item)
                    } else {
                        withAnimation(ToastStack.motion) { drag = 0 }
                    }
                }
        )
        .help("Go to this session")
    }
}

struct WaitingCard: View {
    let session: Session
    let count: Int
    /// Only the icon will show (side strip, closed): no plate behind it.
    var bare = false
    let action: () -> Void
    @State private var animate = false

    var body: some View {
        HStack(spacing: Metrics.symbolGap) {
            ZStack {
                Circle()
                    .fill(Theme.violet.opacity(0.45))
                    .scaleEffect(animate ? 1.45 : 1)
                    .opacity(animate ? 0 : 1)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: animate)
                Circle().fill(Theme.violet)
                Image(systemName: "bell")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: Metrics.symbol, height: Metrics.symbol)
            .onAppear { animate = true }

            VStack(alignment: .leading, spacing: 3) {
                Text(count == 1 ? "1 session needs you" : "\(count) sessions need you")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text("\(session.title) · \(session.elapsed(at: ctx.date))")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0xC9C2DC))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
            Button(action: action) {
                Text("Jump")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.violet))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.card)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card).opacity(bare ? 0 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Shown while "Watch Claude desktop chats" is on but macOS hasn't allowed Accessibility yet.
struct PermissionCard: View {
    /// Only the icon will show (side strip, closed): no plate behind it.
    var bare = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: Metrics.symbolGap) {
            ZStack {
                Circle().fill(Theme.raised)
                Image(systemName: "hand.raised")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.violetLight)
            }
            .frame(width: Metrics.symbol, height: Metrics.symbol)

            VStack(alignment: .leading, spacing: 3) {
                Text("Allow watching the Claude app")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text("Turn on Juggle in Accessibility")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: 0xC9C2DC))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(action: action) {
                Text("Open")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.violet))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.card)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card).opacity(bare ? 0 : 1))
    }
}

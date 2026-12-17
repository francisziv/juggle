import AppKit
import SwiftUI

enum Theme {
    /// What Juggle's surfaces are made of where there is no Liquid Glass (see `glassAvailable`); also the
    /// dark of what is cut out of, or written on, a bright colour.
    static let panel = Color(hex: 0x17141F)
    /// The plate under a hovered row, the search box, a card, a chip. A veil of light and not a paint, so
    /// that it lifts off whatever is behind it: glass over any window, or the panel's own colour.
    static let raised = Color(hex: 0xB9A8FF).opacity(0.10)
    static let card = Color(hex: 0xB9A8FF).opacity(0.09)
    static let ring = Color(hex: 0x3A3350)
    static let violet = Color(hex: 0x7C5CFF)
    /// The violet under white text (a shade deeper, for the text's sake).
    static let violetFill = Color(hex: 0x7656FA)
    static let violetLight = Color(hex: 0x9D85FF)
    static let violetText = Color(hex: 0xB9A8FF)
    static let secondary = Color(hex: 0xA59FB8)
    static let chipText = Color(hex: 0xDCD7EE)
    /// Claude's orange: Claude's side of things (it is working; it has something new for you).
    /// Violet is your side: a session needs you.
    static let claude = Color(hex: 0xD97757)
    /// The orange for small text on a tint of itself.
    static let claudeText = Color(hex: 0xE8916F)
    /// A finished session's title once you have seen it: a step back from white.
    static let settled = Color(hex: 0xE6E1F2)
    /// What Liquid Glass is tinted with: the panel's night colour, a shade more violet. It gives the glass
    /// (its rim and the light in it) Juggle's colour, but it does not make it dark: Liquid Glass keeps a
    /// tint's hue and lets the brightness of what is behind it through, so over a white page tinted glass
    /// is pale. The dark comes from `glassDim`.
    static let glassTint = Color(hex: 0x130F22).opacity(0.65)
    /// A veil of the night colour over the glass, under Juggle's own drawing (Apple's dimming layer for
    /// clear glass over bright content). Glass takes its brightness from the windows behind Juggle, so a
    /// white page would turn it pale; this veil is thick enough that a white page leaves it nearly as dark
    /// as a dark editor does, and every `Ink` colour well above 4.5:1. A little of what is behind still
    /// shows through, blurred.
    static let glassDim = Color(hex: 0x130F22).opacity(0.85)
    /// Light on the glass: a faint white that fades out down the top of a surface, over the veil. It is
    /// what makes a dark surface read as glass, and it looks the same over anything behind.
    static let glassSheen = LinearGradient(
        stops: [.init(color: .white.opacity(0.09), location: 0), .init(color: .white.opacity(0), location: 0.45)],
        startPoint: .top, endPoint: .bottom)

    /// Juggle is drawn as Liquid Glass. That exists from macOS 26 on (and in a build made with tools
    /// that know it); before that, its surfaces are the solid `panel` colour.
    static let glassAvailable: Bool = {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }()
}

extension View {
    /// Liquid Glass in Juggle's tint behind this view, where there is such a thing (see `Theme.glassAvailable`),
    /// darkened by `Theme.glassDim` so it is dark over light windows too, with `Theme.glassSheen`'s light on
    /// it. Always in its dark appearance: glass otherwise follows the Mac's light or dark mode.
    @ViewBuilder func juggleGlass<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            background(ZStack { shape.fill(Theme.glassDim); shape.fill(Theme.glassSheen) })
                .glassEffect(.clear.tint(Theme.glassTint), in: shape)
                .environment(\.colorScheme, .dark)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

private struct StripClosedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The list is closed to a strip: only its icons show.
    var stripClosed: Bool {
        get { self[StripClosedKey.self] }
        set { self[StripClosedKey.self] = newValue }
    }
}

/// What a Juggle surface (the list, a pop-up) is made of: Liquid Glass in Juggle's tint with a lit rim
/// and a shadow round it; where there is no Liquid Glass, the solid panel colour with a hairline round it
/// and a shadow under it. A surface is never outlined in a colour: that reads as "this has the keyboard".
/// What needs you says so on the session itself.
struct Surface<S: InsettableShape>: ViewModifier {
    let shape: S
    var outline: Color = Theme.ring
    var shadow: (opacity: Double, radius: CGFloat, y: CGFloat) = (0.32, 9, 4)

    private static var rim: LinearGradient {
        LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom)
    }

    func body(content: Content) -> some View {
        if Theme.glassAvailable {
            content
                .clipShape(shape)
                .juggleGlass(in: shape)
                // The glass's edge: a rim that catches the light from above.
                .overlay(shape.strokeBorder(Self.rim, lineWidth: 1))
                // The shadows of the shape with the shape itself cut out, so nothing dark is behind the glass.
                .background(
                    ZStack {
                        shape.fill(Color.black)
                            .shadow(color: .black.opacity(shadow.opacity * 0.75), radius: shadow.radius, x: 0, y: shadow.y)
                        shape.fill(Color.black).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                )
        } else {
            content
                .background(Theme.panel)
                .clipShape(shape)
                .overlay(shape.strokeBorder(outline, lineWidth: 1))
                // The shadows come from this plain shape, not from the content, so they are cheap to animate.
                .background(
                    shape.fill(Theme.panel)
                        .shadow(color: .black.opacity(shadow.opacity), radius: shadow.radius, x: 0, y: shadow.y)
                )
        }
    }
}

extension View {
    /// For what stands beside the list's icons: out of sight while the list is closed to a strip.
    func besideIcons() -> some View { modifier(BesideIcons()) }
    func ink(_ ink: Ink) -> some View { foregroundColor(ink.colour) }
}

/// The colours of small text that are lighter on Liquid Glass than on the solid panel: a bright page
/// behind the glass lifts it, and each of these stays above 4.5:1 on it even with a blank white page
/// there, on the glass itself and on the plates laid on it (a row under the mouse, a card).
enum Ink {
    /// Second lines and quiet symbols.
    case quiet
    /// "Working", and what else is said in Claude's orange.
    case working
    /// "Needs you".
    case needsYou

    var colour: Color {
        let onGlass = Theme.glassAvailable
        switch self {
        case .quiet: return onGlass ? Color(hex: 0xDCD7EE) : Theme.secondary
        case .working: return onGlass ? Color(hex: 0xFBCDBB) : Theme.claudeText
        case .needsYou: return onGlass ? Color(hex: 0xDCD3FF) : Theme.violetText
        }
    }
}

private struct BesideIcons: ViewModifier {
    @Environment(\.stripClosed) private var closed
    func body(content: Content) -> some View { content.opacity(closed ? 0 : 1).accessibilityHidden(closed) }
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
        // The list keeps to the side of its window it hangs from, so that while the window is still
        // the size of a list that has just shrunk, the list shrinks towards that side.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: controller.listFromBottom ? .bottom : .top)
    }
}

/// Which row the pointer is on.
final class RowHover: ObservableObject {
    static let shared = RowHover()
    @Published var id: String?
}

/// A row coming or going opens or closes from its top, at the pace the rows under it move: the row
/// below is never over it, as it would be over a row that only faded where it was.
private struct Collapse: ViewModifier {
    let shown: CGFloat

    func body(content: Content) -> some View {
        content
            .mask { Rectangle().scaleEffect(x: 1, y: shown, anchor: .top) }
            .opacity(shown)
    }
}

extension AnyTransition {
    static var collapse: AnyTransition {
        .modifier(active: Collapse(shown: 0), identity: Collapse(shown: 1))
    }
}

/// The round button: drag it anywhere, hover it to open the list.
/// It juggles one ball per working session and counts the sessions that changed unseen.
struct WidgetButton: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let markSize: CGFloat = 42

    /// What the button shows, in words.
    private var summary: String {
        var parts: [String] = []
        if store.waitingCount > 0 { parts.append("\(store.waitingCount) need you") }
        if store.thinkingCount > 0 { parts.append("\(store.thinkingCount) working") }
        if store.unseenCount > 0 { parts.append("\(store.unseenCount) changed since you last looked") }
        return parts.isEmpty ? "Nothing new" : parts.joined(separator: ", ")
    }

    var body: some View {
        // Nothing is drawn (and nothing moves) while the button is not on screen: hidden, or the
        // side strip is showing instead.
        if controller.style == .button && controller.widgetShown { button }
    }

    @ViewBuilder private var button: some View {
        let needsYou = store.waitingCount > 0
        ZStack {
            disc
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
                .animation(pulse ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: pulse)
            JuggleMark(working: store.thinkingCount)
                .frame(width: Self.markSize, height: Self.markSize)
        }
        .frame(width: Metrics.circle, height: Metrics.circle)
        // On the rim, top right, and reaching past it: clear of the mark.
        .overlay(alignment: .topTrailing) {
            if store.unseenCount > 0 {
                CountBadge(count: store.unseenCount)
                    .offset(x: 6, y: -6)
                    .help("\(store.unseenCount) changed since you last looked")
            }
        }
        .contentShape(Circle())
        .pointer(.openHand, menu: true)
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in
                    Pointer.hold(.closedHand)
                    controller.dragChanged()
                }
                .onEnded { _ in
                    controller.dragEnded()
                    Pointer.letGo()
                }
                .exclusively(before: TapGesture().onEnded { controller.toggle() })
        )
        // (The ring starts to pulse when a session comes to need you, not only if one did at launch.)
        .onAppear { pulse = needsYou && !reduceMotion }
        .onChange(of: needsYou) { pulse = $0 && !reduceMotion }
        .contextMenu { WidgetMenu(store: store, controller: controller) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Juggle")
        .accessibilityValue(summary)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { controller.toggle() }
        .padding(Metrics.badgeRoom)
    }

    @ViewBuilder private var disc: some View {
        if Theme.glassAvailable {
            Color.clear.juggleGlass(in: Circle())
        } else {
            // A touch lighter at the top, so it reads as a lit surface and not a flat hole.
            Circle().fill(Theme.panel)
            Circle().fill(LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center))
        }
    }
}

/// How many sessions changed without the user going to them.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 11, weight: .bold))
            .monospacedDigit()
            .foregroundColor(Theme.panel)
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
        // The same items, in the same words and order, as the menu bar icon's menu (a right-click menu
        // can hold only the system's own items: the modes are a picker here, not pictures).
        Button { controller.toggleVisibility() } label: { Label("Hide Widget", systemImage: "eye.slash") }
            .keyboardShortcut("j", modifiers: [.control, .option])
        Divider()
        Picker("Show As", selection: $controller.style) {
            Label("Side Strip", systemImage: "sidebar.right").tag(WidgetStyle.strip)
            Label("Round Widget", systemImage: "circle.circle").tag(WidgetStyle.button)
        }
        .pickerStyle(.inline)
        Divider()
        Section("The List") {
            Picker("The List", selection: $controller.keepListOpen) {
                Label("Opens on Hover", systemImage: "cursorarrow.rays").tag(false)
                Label("Always Open", systemImage: "pin").tag(true)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Toggle(isOn: $store.grouped) { Label("Group by Account", systemImage: "person.2") }
        }
        Divider()
        Section("Sessions") {
            Button { store.clearDone() } label: { Label("Clear Finished Sessions", systemImage: "checkmark.circle") }
            Button { RemoveAllSessions.confirm(store) } label: { Label("Remove All Sessions…", systemImage: "trash") }
                .disabled(store.sessions.isEmpty)
            Toggle(isOn: $store.watchDesktop) { Label("Watch Claude Desktop Chats (Beta)", systemImage: "macwindow") }
            if store.watchDesktop {
                Button("Save Claude App Debug Snapshot") { store.saveDesktopDebugSnapshot() }
            }
        }
        Divider()
        Button { NSApp.terminate(nil) } label: { Label("Quit Juggle", systemImage: "power") }
    }
}

/// The open list: every session of the last 24 hours, as one list or grouped by where it lives and by account.
struct SessionList: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        let groups = store.groups
        // Side strip, closed: the same list, cut down to its left end, where the icons are, with the
        // margins they have in the open list. On the screen's right edge the list is pushed over to put
        // that end at the edge, and slides out from there as it opens: the icons travel sideways, each
        // in its own row.
        let compact = controller.compact
        let tuck = compact && controller.alignRight ? Metrics.listWidth - Metrics.strip : 0
        let shape = ListShape(lead: tuck, width: compact ? Metrics.strip : Metrics.listWidth, radius: 22)
        VStack(alignment: .leading, spacing: 0) {
            header
            SearchBox(query: $store.query, bare: compact,
                      // Return goes to the first session found; Esc on an empty box gives the keyboard back.
                      onSubmit: { if !store.query.isEmpty, let first = groups.first?.sessions.first { go(to: first) } },
                      onLeave: { controller.leaveSearch() })
                .padding(.horizontal, Metrics.gutter)
                .frame(height: Metrics.search, alignment: .top)

            FadingScroll(height: controller.scrollHeight, iconColumn: Metrics.margin + Metrics.symbol + 5) {
                VStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        // The list keeps its height while you search, so an empty result shows in place.
                        VStack(spacing: 6) {
                            if !store.query.isEmpty {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18, weight: .medium))
                            }
                            Text(store.query.isEmpty ? "No open Claude sessions" : "No results found")
                                .font(.system(size: 12))
                        }
                        .ink(.quiet)
                        .frame(maxWidth: .infinity, minHeight: controller.scrollHeight, maxHeight: controller.scrollHeight)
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
                        let rows = folded ? [] : group.sessions
                        VStack(spacing: Metrics.rowSpacing) {
                            ForEach(rows) { session in
                                SessionRow(session: session, compact: compact, loose: !group.headed,
                                           armed: controller.rowButtonsArmed,
                                           action: { go(to: session) },
                                           onPin: { store.togglePin(session.id) },
                                           onClose: { store.remove(session.id) })
                                .equatable()
                                .transition(.collapse)
                                .contextMenu {
                                    Button(session.pinned ? "Unpin" : "Pin to Top") { store.togglePin(session.id) }
                                    Button("Remove from List") { store.remove(session.id) }
                                    Divider()
                                    WidgetMenu(store: store, controller: controller)
                                }
                            }
                        }
                        // A session that changes place (it needs you, it finished) moves there, and a
                        // folded group's rows fade, instead of the list jumping from one order to the next.
                        .animation(PanelController.reduceMotion ? nil : PanelController.stripMotion, value: rows.map(\.id))
                    }
                }
                .padding(.horizontal, Metrics.gutter)
            }

            if let id = controller.waitingCard, let waiting = store.sessions.first(where: { $0.id == id }) {
                WaitingCard(session: waiting, count: store.waitingCount, bare: compact) { go(to: waiting) }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, Metrics.cardTop)
            }

            if store.desktopNeedsPermission {
                PermissionCard(bare: compact) { store.requestDesktopPermission() }
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.top, Metrics.cardTop)
            }

            if let folder = store.sharedFolder {
                let name = (folder as NSString).lastPathComponent
                // (Information, not a session that needs you: drawn quiet, violet stays for that.)
                PermissionCard(bare: compact, symbol: "person.2", tint: .quiet, title: "Two Claude apps, one login",
                               detail: "In \u{201C}\(name)\u{201D}", button: "Fix\u{2026}") {
                    Self.explainSharedFolder(folder, then: store.acknowledgeSharedFolder)
                }
                .help("Both copies of Claude use \(folder)")
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, Metrics.cardTop)
                .transition(PanelController.reduceMotion ? .opacity : .collapse)
            }
        }
        .padding(.bottom, Metrics.bottom)
        .frame(width: Metrics.listWidth)
        .environment(\.stripClosed, compact) // (what stands beside the icons goes out of sight)
        .offset(x: tuck)
        .allowsHitTesting(!compact) // the strip only shows; it opens before anything in it can be clicked
        // (The shadow stays within the room the window leaves around the list.)
        .modifier(Surface(shape: shape, outline: Theme.violetText.opacity(0.18),
                          shadow: compact ? (0.3, 9, 4) : (0.34, 12, 6)))
        .contextMenu { WidgetMenu(store: store, controller: controller) }
    }

    /// Goes to a session. A search has then done its work: it ends, so the list can close again.
    private func go(to session: Session) {
        store.jump(to: session)
        if !store.query.isEmpty { store.query = "" }
    }

    /// The mark and the name. It is also the handle the open list is moved by.
    private var header: some View {
        HStack(spacing: Metrics.symbolGap) {
            Tile().overlay(JuggleMark(working: store.thinkingCount).frame(width: 30, height: 30))
            Text("Juggle")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .besideIcons()
            Spacer(minLength: 0)
            if store.unseenCount > 0 {
                Text("\(store.unseenCount) unseen")
                    .font(.system(size: 11, weight: .semibold))
                    .ink(.working)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(Theme.claude.opacity(0.16)))
            }
            Grip()
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, Metrics.margin)
        .frame(height: Metrics.header, alignment: .top)
        // The whole header is the handle the open list is moved by; the grip says so.
        .overlay(DragHandle(onDrag: { controller.listDragChanged() }, onEnd: { controller.listDragEnded() })
            .pointer(.openHand, menu: true)
            .help("Drag to move Juggle"))
    }

    /// What sharing a folder means, and the way out: the command that starts a copy on a folder of its own.
    static func explainSharedFolder(_ folder: String, then dontShowAgain: () -> Void) {
        let alert = NSAlert()
        alert.messageText = "Two copies of Claude share one folder"
        alert.informativeText = "Both use \(folder), so they share one login: signing in to another account in "
            + "either one changes it for both the next time they start.\n\nTo keep an account apart, quit one copy "
            + "and start it on a folder of its own with the command below (Copy Command puts it on the clipboard)."
        let command = "open -n -a Claude --args --user-data-dir=\"$HOME/Library/Application Support/Claude-2\""
        let field = NSTextField(labelWithString: command)
        field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        field.isSelectable = true
        alert.accessoryView = field
        alert.addButton(withTitle: "Copy Command")
        alert.addButton(withTitle: "Don\u{2019}t Show Again")
        alert.addButton(withTitle: "Cancel")
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        case .alertSecondButtonReturn:
            dontShowAgain()
        default:
            break
        }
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
        .ink(.quiet)
        .frame(width: 20, height: Metrics.symbol, alignment: .trailing) // (its dots end on the list's margin)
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
        override func mouseDown(with event: NSEvent) {
            moved = false
            Pointer.hold(.closedHand) // (the hand closes as it takes hold, as in any Mac app)
        }
        override func mouseDragged(with event: NSEvent) {
            moved = true
            onDrag?()
        }
        override func mouseUp(with event: NSEvent) {
            if moved { onEnd?() }
            moved = false
            Pointer.letGo()
        }
        override func cursorUpdate(with event: NSEvent) { Pointer.refresh() }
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
                    .opacity(bare ? 0 : hovering ? 1 : 0.62)
                    .frame(width: Metrics.symbol)
                label
                    // The name first (the chips give way to it), but folded it leaves room for at least one.
                    .frame(maxWidth: folded ? 170 : .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    .besideIcons()
                Spacer(minLength: 6)
                if folded {
                    // As many of the chips as fit beside the name, the most pressing first.
                    ViewThatFits(in: .horizontal) {
                        chips(upTo: 4)
                        chips(upTo: 3)
                        chips(upTo: 2)
                        chips(upTo: 1)
                    }
                    .besideIcons()
                }
            }
            .foregroundColor(hovering ? .white : Theme.chipText)
            .padding(.horizontal, Metrics.inner)
            .padding(.bottom, 3)
            .frame(maxWidth: .infinity, minHeight: Metrics.groupLabel, maxHeight: Metrics.groupLabel, alignment: .bottomLeading)
            // Closed to a strip, an arrow would say "scroll". There a group is a short line between icons, and
            // a folded one three dots in the colour of what is going on inside: in the icons' column, centred
            // in the header, which is the middle of the air between the icons above and below it.
            .overlay(alignment: .leading) {
                stripSign.frame(width: Metrics.symbol).padding(.leading, Metrics.inner).opacity(bare ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .pointer(.pointingHand, menu: true)
        .help(folded ? "Show these sessions" : "Fold this group")
    }

    /// A section label, not a third kind of title: where the sessions run, in small tracked capitals, then
    /// the account in plain case, each a step quieter than a session's second line. So a title (white,
    /// mixed case), its second line and the label above them read apart at a glance. Short of room, the
    /// account gives way first and loses its end, as text does everywhere else in the list.
    private var label: some View {
        let parts = group.label.components(separatedBy: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(parts[0].uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(Theme.chipText.opacity(hovering ? 0.95 : 0.62))
                .layoutPriority(1)
            if parts.count > 1 {
                Text(parts.dropFirst().joined(separator: " · "))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(Theme.chipText.opacity(hovering ? 0.8 : 0.55))
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }

    @ViewBuilder private var stripSign: some View {
        if folded {
            let colour = group.waiting > 0 ? Theme.violetLight : group.thinking > 0 || group.unseen > 0 ? Theme.claude : Ink.quiet.colour
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(colour).frame(width: 3, height: 3) }
            }
        } else {
            Hairline()
        }
    }

    /// What is going on inside a folded group, most pressing first: needs you, working, unseen, how many.
    private func chips(upTo limit: Int) -> some View {
        var all: [(String, Color, Color)] = []
        if group.waiting > 0 { all.append(("\(group.waiting) need\(group.waiting == 1 ? "s" : "") you", .white, Theme.violetFill)) }
        if group.thinking > 0 { all.append(("\(group.thinking) working", Ink.working.colour, Theme.raised)) }
        if group.unseen > 0 { all.append(("\(group.unseen) unseen", Ink.working.colour, Theme.claude.opacity(0.16))) }
        all.append(("\(group.sessions.count)", Theme.chipText, Theme.raised))
        return HStack(spacing: 6) {
            ForEach(Array(all.prefix(limit).enumerated()), id: \.offset) { _, c in chip(c.0, text: c.1, fill: c.2) }
        }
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
    /// How wide the column of icons at its left is.
    var iconColumn: CGFloat = 0
    @ViewBuilder var content: () -> Content
    /// How strong the fade is at each edge. Kept in an object this view does not watch, so that scrolling
    /// draws the mask again and not every row.
    @State private var fade = FadeStrength()
    @Environment(\.stripClosed) private var closed

    /// How far from an edge the fade reaches.
    private static var reach: CGFloat { 24 }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content()
                // Closed to a strip, the list is at its top: the icons that show are the first ones,
                // which is where pop-ups and the "needs you" card take them to be. (The watcher rolls
                // it back as the list closes.)
                .background(ScrollWatcher(reach: Self.reach, atTop: closed) { [fade] in if fade.edges != $0 { fade.edges = $0 } })
        }
        .frame(height: height)
        // The fade thins the content itself out towards the edge (so it works on any surface behind it).
        // Over the icons it is only as deep as the air under a row, so an icon at rest is never dimmed
        // (a dimmer icon would read as another state); the text beside them thins out over more.
        .mask { FadeMask(fade: fade, iconColumn: iconColumn, reach: Self.reach) }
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

/// Filters the list as you type. Esc clears it.
struct SearchBox: View {
    @Binding var query: String
    /// Only the magnifier will show (side strip, closed): no plate behind it.
    var bare = false
    /// Return was pressed.
    var onSubmit: () -> Void = {}
    /// Esc was pressed with nothing typed.
    var onLeave: () -> Void = {}

    var body: some View {
        HStack(spacing: Metrics.symbolGap) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .ink(.quiet)
                .opacity(bare ? 0.75 : 1) // (closed, it is a sign, not a button: quieter than the sessions)
                .frame(width: Metrics.symbol)
            TextField("", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .onExitCommand { if query.isEmpty { onLeave() } else { query = "" } }
                .onSubmit(onSubmit)
                .accessibilityLabel("Search sessions")
                // (Its prompt is drawn here: the system's own is too faint to read on this ground.)
                .overlay(alignment: .leading) {
                    Text("Search sessions")
                        .font(.system(size: 13))
                        .ink(.quiet)
                        .opacity(query.isEmpty ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .besideIcons()
                .pointer(.iBeam, menu: true)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .ink(.quiet)
                }
                .buttonStyle(.plain)
                .frame(width: 12) // (ends on the list's margin, like the rows' buttons)
                .contentShape(Rectangle().inset(by: -8))
                .pointer(.pointingHand)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.searchField)
        .background(RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous).fill(Theme.raised).opacity(bare ? 0 : 1))
    }
}

/// The Juggle mark: balls on a three-loop knot (a trefoil), one loop up and two below.
/// While sessions are working, one ball per working session travels along it.
/// When nothing is working, there are no balls: only the path.
///
/// It is on screen all day, so the balls are kept calm: soft colours, slow movement, no hard edges.
struct JuggleMark: View {
    /// How many sessions are working right now.
    var working: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        // 30 frames a second: the balls move slowly, and each frame is a pass over the whole window.
        // With Reduce Motion they are drawn where they are and stay there.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active || reduceMotion)) { timeline in
            Canvas { context, size in
                Self.draw(in: &context, size: size, working: working,
                          time: timeline.date.timeIntervalSinceReferenceDate * 0.85) { Self.balls[$0].pace }
            }
        }
    }

    /// The mark at `time` (in the balls' own units: a pace of 1 goes round the knot once every 2π), with
    /// `working` balls, ball `i` going at `pace(i)`. A function of its own so a picture can be drawn at any moment.
    static func draw(in context: inout GraphicsContext, size: CGSize, working: Int, time: Double,
                     pace: (Int) -> Double) {
        let w = size.width, h = size.height
        let reach = w * 0.37
        // A trefoil knot, seen from the front: its loops reach `reach` from the knot's middle, and
        // it is centred in the frame by its height (it reaches 3 up and 2.06 down, in its own units).
        func point(_ u: Double) -> CGPoint {
            let k = Double(reach) / 3
            let x = sin(u) + 2 * sin(2 * u)
            let y = cos(u) - 2 * cos(2 * u) + 0.47
            return CGPoint(x: Double(w) / 2 + k * x, y: Double(h) / 2 + k * y)
        }
        var track = Path()
        for i in 0...240 {
            let p = point(Double(i) / 240 * 2 * .pi)
            if i == 0 { track.move(to: p) } else { track.addLine(to: p) }
        }
        track.closeSubpath()
        context.stroke(
            track,
            with: .linearGradient(Gradient(colors: [Theme.violet, Theme.claude]),
                                  startPoint: CGPoint(x: 0, y: h / 2), endPoint: CGPoint(x: w, y: h / 2)),
            style: StrokeStyle(lineWidth: lineWidth(for: w), lineCap: .round, lineJoin: .round)
        )

        // Up to 8 balls are drawn; past that they would be too small to count anyway.
        let count = min(working, balls.count)
        // Balls get smaller as they get more numerous, so they don't crowd the path.
        let unit = w * (count <= 3 ? 0.085 : max(0.055, 0.3 / CGFloat(count)))

        func draw(_ index: Int, at u: Double, scale: CGFloat, opacity: Double) {
            let ball = balls[index]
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
            let pace = pace(i)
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

/// The "Claude is working" mark: a burst of rays that ripples and slowly turns, in Claude's orange.
/// Drawn here (not Anthropic's artwork), after the spinner Claude shows while it thinks.
struct ClaudeSpark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                Self.drawRays(in: &context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    /// The rays at time `t`. A function of its own, with every type spelled out, so the compiler need not
    /// work the whole drawing out inside the view's body (it gave up: "unable to type-check this expression
    /// in reasonable time").
    private static func drawRays(in context: inout GraphicsContext, size: CGSize, time t: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius: Double = Double(min(size.width, size.height)) / 2
        let rays = 10
        let style = StrokeStyle(lineWidth: CGFloat(radius * 0.24), lineCap: .round)
        for i in 0..<rays {
            let angle: Double = Double(i) / Double(rays) * 2 * .pi + t * 0.6
            // A wave runs around the rays, so they stretch and shrink one after another.
            let wave: Double = 0.5 + 0.5 * sin(t * 5 - Double(i) * 1.26)
            let length: Double = radius * (0.5 + 0.5 * wave)
            let inner: Double = radius * 0.14
            let dx: Double = cos(angle), dy: Double = sin(angle)
            var ray = Path()
            ray.move(to: CGPoint(x: Double(center.x) + dx * inner, y: Double(center.y) + dy * inner))
            ray.addLine(to: CGPoint(x: Double(center.x) + dx * length, y: Double(center.y) + dy * length))
            context.stroke(ray, with: .color(Theme.claude), style: style)
        }
    }
}

/// The "ChatGPT or Codex is working" mark: OpenAI's knot, white, turning as slowly as Claude's spark does.
struct OpenAIKnot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let turn = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.6
            Image(nsImage: Self.knot)
                .resizable()
                .renderingMode(.template)
                .interpolation(.high)
                .foregroundColor(.white.opacity(0.96))
                .rotationEffect(.radians(turn.truncatingRemainder(dividingBy: 2 * .pi)))
        }
    }

    private static let knot = NSImage(data: Data(svg.utf8)) ?? NSImage()
    private static let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 24 24"><path d="\(outline)"/></svg>
        """
    // (The knot's outline, as one SVG path.) swiftlint:disable:next line_length
    private static let outline = "M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z"
}

struct SessionRow: View, Equatable {
    let session: Session
    /// Only the icon will show (side strip, closed): no background, and the "unseen" dot on the icon.
    var compact = false
    /// Under no group header (pinned, or the list has no groups): the row says where the session lives.
    var loose = false
    /// Whether the pin and remove buttons may come up under the mouse (see `rowButtonsArmed`).
    var armed = true
    let action: () -> Void
    let onPin: () -> Void
    let onClose: () -> Void
    /// The pointer is on this row, as far as this row knows; see `hovering`.
    @State private var pointerIn = false
    @ObservedObject private var hover = RowHover.shared
    /// Under the pointer. Only one row at a time: when rows move under a pointer that holds still, the
    /// row it has left may not hear so until the pointer moves, and would keep its buttons until then.
    private var hovering: Bool { pointerIn && hover.id == session.id }
    @State private var hoveringClose = false
    @State private var hoveringPin = false

    /// The remove and pin buttons, side by side with a little air between them (two small targets
    /// that do different things). Their glyphs sit in 24 pt of room each, so the two reach `overhang`
    /// past the row's text for the last glyph (the pin, there also at rest on a pinned row) to end on
    /// the list's right margin; `buttons` is what they cover of the text's width.
    private static let overhang: CGFloat = -7
    private static let buttonGap: CGFloat = 4
    private static let buttons: CGFloat = 48 + buttonGap + overhang

    /// A row is drawn again only when what it shows changed (the list around it changes often: a
    /// working session reports many times a minute). The actions only ever act on `session`.
    static func == (a: SessionRow, b: SessionRow) -> Bool {
        a.session == b.session && a.compact == b.compact && a.loose == b.loose && a.armed == b.armed
    }

    var body: some View {
        let showButtons = hovering && armed
        let restMark: CGFloat = session.pinned ? 14 : 0
        Button(action: action) {
            HStack(spacing: Metrics.symbolGap) {
                StatusDot(status: session.status, size: Metrics.symbol, unseen: session.unseen, failed: session.failed,
                          lifted: hovering && !compact, openAI: session.isOpenAI)
                    .id(session.status) // restart the animation when the status changes
                    // A new state comes in over the old one instead of replacing it in one frame.
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    // The "unseen" dot rides on the icon, closed and open alike: there are as many dots
                    // as the count of unseen sessions says. (A session that needs you says so already.)
                    .modifier(UnseenMark(shown: session.marked))
                // Under no group header, the row's own line says where the session lives.
                SessionText(session: session, origin: loose ? session.originLabel : nil)
                    .help(loose ? session.groupLabel : "")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .besideIcons()
                    // The text has the row's whole width; while the buttons are up, it fades out under them.
                    .mask(alignment: .trailing) {
                        HStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: showButtons ? 16 : 0)
                            Color.clear.frame(width: showButtons ? Self.buttons - restMark : 0)
                        }
                    }
            }
            .padding(.trailing, restMark)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // (Closed to a strip its words are out of sight, not out of reach: the row still says them.)
        .accessibilityLabel("\(session.shownTitle), \(session.statusLabel)\(session.marked ? ", changed since you last looked" : "")")
        // One place at the end of the row. At rest: the pin of a pinned session. While the mouse is on
        // the row: the remove button and, in that same place, the pin button. All end on the list's
        // right margin.
        .overlay(alignment: .trailing) {
            ZStack(alignment: .trailing) {
                // (In the very place, and at the size, of the pin button that replaces it under the mouse.)
                Image(systemName: "pin.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .ink(.quiet)
                    .frame(width: 24, height: 24)
                    .padding(.trailing, Self.overhang)
                    .opacity(session.pinned && !showButtons ? 1 : 0)
                HStack(spacing: Self.buttonGap) {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(hoveringClose ? .white : Ink.quiet.colour)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(hoveringClose ? 0.14 : 0)))
                            .contentShape(Circle().inset(by: 2))
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringClose = $0 }
                    .help("Remove from list")
                    .accessibilityLabel("Remove from list")
                    Button(action: onPin) {
                        Image(systemName: session.pinned ? "pin.slash" : "pin")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(hoveringPin ? .white : Ink.quiet.colour)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(hoveringPin ? 0.14 : 0)))
                            .contentShape(Circle().inset(by: 2))
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringPin = $0 }
                    .help(session.pinned ? "Unpin" : "Pin to top")
                    .accessibilityLabel(session.pinned ? "Unpin" : "Pin to top")
                }
                .padding(.trailing, Self.overhang)
                .opacity(showButtons ? 1 : 0) // only while the mouse is on the row
                .allowsHitTesting(showButtons) // (otherwise a click there goes to the session, like the rest of the row)
            }
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.row)
        // A session that needs you has its plate in the closed strip too: a tile behind its icon, which
        // widens to the whole row as the list opens. It is how the strip says "this one needs you".
        .background(alignment: .leading) {
            plate
                .frame(maxWidth: compact ? Metrics.row : .infinity)
                .opacity(compact && session.status != .waiting ? 0 : 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous))
        // The plate and the buttons come at once under the mouse, and leave gently after it.
        .animation(hovering ? nil : .easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.2), value: session.status)
        .onHover { inside in
            pointerIn = inside
            if inside { hover.id = session.id } else if hover.id == session.id { hover.id = nil }
        }
        .pointer(.pointingHand, menu: true)
        .help(session.project.isEmpty ? session.title : "\(session.title) · \(session.project)")
    }

    @ViewBuilder private var plate: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous)
        if session.status == .waiting {
            let lit = hovering || compact
            shape.fill(LinearGradient(
                colors: [Theme.violet.opacity(lit ? 0.30 : 0.20), Theme.violet.opacity(lit ? 0.14 : 0.07)],
                startPoint: .leading, endPoint: .trailing
            ))
        } else {
            shape.fill(Theme.raised).opacity(hovering ? 1 : 0)
        }
    }
}

/// A session's title, and under it its status, how long ago, and its project folder.
struct SessionText: View {
    let session: Session
    var extra: String?
    /// Where the session lives ("CLI · you@work.com"), for rows shown outside a group.
    var origin: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // A finished session you have seen steps back; anything live or new is in full white.
            let settled = session.status == .done && !session.unseen
            Text(session.shownTitle)
                .font(.system(size: 13, weight: settled ? .medium : .semibold))
                .foregroundColor(settled ? Theme.settled : .white)
                .lineLimit(1)
                .truncationMode(.tail)
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                // Where it lives comes before the project, which is left out when both do not fit.
                ViewThatFits(in: .horizontal) {
                    line(at: ctx.date, project: true)
                    line(at: ctx.date, project: origin?.isEmpty ?? true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.shownTitle), \(extra ?? session.statusLabel)\(session.marked ? ", changed since you last looked" : "")")
    }

    /// The second line: what state it is in (in that state's colour; a finished session's icon says it
    /// already), since when, and where it lives.
    private func line(at date: Date, project: Bool) -> some View {
        var parts = [session.elapsed(at: date)]
        if let origin, !origin.isEmpty { parts.append(origin) }
        if project, !session.project.isEmpty { parts.append(session.project) }
        let grey = Ink.quiet.colour
        let rest = Text(parts.joined(separator: " · ")).foregroundColor(grey)
        let word: Text? = {
            // (A pop-up brings its own word: what just happened.)
            let finished = session.failed ? Session.failedLabel : nil
            guard let label = extra ?? (session.status == .done ? finished : session.status.label) else { return nil }
            switch session.status {
            case .thinking: return Text(label).foregroundColor(Ink.working.colour).fontWeight(.medium)
            case .waiting: return Text(label).foregroundColor(Ink.needsYou.colour).fontWeight(.semibold)
            case .done: return Text(label).foregroundColor(Theme.chipText).fontWeight(.medium)
            }
        }()
        return (word.map { $0 + Text(" · ").foregroundColor(grey) + rest } ?? rest)
            .font(.system(size: 11))
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// One symbol per status: Claude's spinner (or OpenAI's knot) = thinking, "?" = needs you, check = done.
struct StatusDot: View {
    let status: SessionStatus
    var size: CGFloat = Metrics.symbol
    /// Changed since you last went to it: a finished session's icon is then bright, else it steps back.
    var unseen = false
    /// It stopped on an error: a finished session then shows "!" for its check.
    var failed = false
    /// The mouse is on its row: the icon comes up a little, so it does not sink into the row's plate.
    var lifted = false
    /// A ChatGPT or Codex session: while it works it shows OpenAI's knot, not Claude's spark.
    var openAI = false
    @State private var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale = size / 32
        ZStack {
            switch status {
            case .thinking where openAI:
                Bead(top: .white.opacity(0.20 + lift), bottom: .white.opacity(0.08 + lift),
                     rimTop: .white.opacity(0.40), rimBottom: .white.opacity(0.03))
                OpenAIKnot().frame(width: 18 * scale, height: 18 * scale)
            case .thinking:
                // Orange is Claude's: a warm disc, and Claude's spark turning in it.
                Bead(top: Theme.claude.opacity(0.17 + lift), bottom: Theme.claude.opacity(0.07 + lift),
                     rimTop: Theme.claude.opacity(0.7), rimBottom: Theme.claude.opacity(0.10))
                ClaudeSpark().frame(width: 16 * scale, height: 16 * scale)
            case .waiting:
                // Violet is yours: the one solid icon in the column, and the only one that moves you.
                Circle()
                    .fill(Theme.violet.opacity(0.4))
                    .scaleEffect(animate ? 1.4 : 1)
                    .opacity(animate ? 0 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 1.6).delay(1.2).repeatForever(autoreverses: false), value: animate)
                Bead(top: Color(hex: 0x9580FF), bottom: Color(hex: 0x6040E8),
                     rimTop: .white.opacity(0.4), rimBottom: .white.opacity(0.02))
                    .shadow(color: Theme.violet.opacity(0.35), radius: 3, x: 0, y: 1)
                Image(systemName: "questionmark")
                    .font(.system(size: 15 * scale, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.2), radius: 0, x: 0, y: 1)
                    .offset(y: -0.5)
            case .done:
                // Quiet on purpose: most of a 24-hour list is finished sessions. One you have not seen
                // yet is lit; one you have is dimmed.
                Bead(top: .white.opacity((unseen ? 0.20 : 0.09) + lift), bottom: .white.opacity((unseen ? 0.08 : 0.035) + lift),
                     rimTop: .white.opacity(unseen ? 0.40 : 0.20), rimBottom: .white.opacity(0.03))
                Image(systemName: failed ? "exclamationmark" : "checkmark")
                    .font(.system(size: (failed ? 13 : 11.5) * scale, weight: .bold))
                    .foregroundColor(.white.opacity(unseen ? 0.96 : 0.6))
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.25), value: unseen)
        .onAppear { animate = true }
        .accessibilityHidden(true) // (its row says the state in words)
    }

    private var lift: Double { lifted ? 0.07 : 0 }
}

/// The body of a session's icon: a disc lit from above, with a fine bright rim, as the Mac draws its
/// own. Painted, not glass: it sits on the list, which is itself glass.
struct Bead: View {
    let top: Color
    let bottom: Color
    let rimTop: Color
    let rimBottom: Color

    var body: some View {
        Circle().fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(Circle().strokeBorder(LinearGradient(colors: [rimTop, rimBottom], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// The plate under one of Juggle's own symbols (its mark, a card's sign). Square-cornered where the
/// sessions' icons are round: circles are sessions, squares are Juggle.
struct Tile: View {
    /// Solid violet, lit from above: Juggle's own sign that something needs you.
    var filled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let fill = filled ? [Color(hex: 0x9580FF), Color(hex: 0x6040E8)] : [Theme.violetText.opacity(0.16), Theme.violetText.opacity(0.06)]
        shape.fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(filled ? 0.4 : 0.28), .white.opacity(filled ? 0.02 : 0.03)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Theme.violet.opacity(filled ? 0.35 : 0), radius: 3, x: 0, y: 1)
            .frame(width: Metrics.symbol, height: Metrics.symbol)
    }
}

/// The pop-ups' window: beside the side strip one stands next to each session's icon; next to the
/// round button they stack.
struct ToastWindowView: View {
    @ObservedObject var model: ToastModel

    var body: some View {
        Group {
            if model.beside { ToastCallouts(model: model) } else { ToastStack(model: model) }
        }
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
                    .offset(y: (model.slots[item.id] ?? Metrics.markSlot) - Metrics.callout / 2)
                    // It comes out of the strip and goes back into it.
                    .transition(PanelController.reduceMotion ? .opacity : .offset(x: model.onRight ? -14 : 14).combined(with: .opacity))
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
    /// No wider than this: it lies over what you are working on.
    private static let widest: CGFloat = 300

    var body: some View {
        let waiting = item.session.status == .waiting
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(item.session.shownTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(item.text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(waiting ? Ink.needsYou.colour : Theme.chipText)
                .lineLimit(1)
                .fixedSize()
        }
        // The dismiss button comes up over the end of the line, which fades out under it: the pill
        // keeps its width, and nothing slides under the mouse.
        .mask(alignment: .trailing) {
            HStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: hovering ? 12 : 0)
                Color.clear.frame(width: hovering ? 16 : 0)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Metrics.callout)
        .frame(maxWidth: Self.widest, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .overlay(alignment: .trailing) {
            Button { model.onClose?(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .ink(.quiet)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
            .opacity(hovering ? 1 : 0)
            .allowsHitTesting(hovering)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .background(waiting ? Capsule().fill(Self.needsYou) : nil)
        .modifier(Surface(shape: Capsule(), shadow: (0.32, 8, 3)))
        .contentShape(Capsule())
        .onHover {
            hovering = $0
            model.onItemHover?(item, $0)
        }
        .onTapGesture { model.onOpen?(item) }
        .pointer(.pointingHand)
        .help("Go to this session")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.onOpen?(item) }
    }

    /// The violet plate of a session that needs you, as its row has it in the list.
    static let needsYou = LinearGradient(colors: [Theme.violet.opacity(0.30), Theme.violet.opacity(0.10)],
                                         startPoint: .leading, endPoint: .trailing)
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
    static let gap: CGFloat = 8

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
                    .transition(PanelController.reduceMotion ? .opacity : .offset(y: -away * Metrics.toast * 0.9).combined(with: .opacity))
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
            StatusDot(status: session.status, size: Metrics.symbol, unseen: true, failed: session.failed,
                      openAI: session.isOpenAI)
                .id(session.status)
            SessionText(session: session, extra: item.text, origin: session.originLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The text has the card's whole width; under the mouse it fades out under the button.
                .mask(alignment: .trailing) {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: hovering ? 14 : 0)
                        Color.clear.frame(width: hovering ? 18 : 0)
                    }
                }
        }
        .opacity(behind ? 0 : 1)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.25), value: behind)
        .padding(.horizontal, Metrics.margin)
        .frame(width: Metrics.toastWidth, height: Metrics.toast)
        .overlay(alignment: .trailing) {
            Button { model.onClose?(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .ink(.quiet)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, Metrics.margin - 7) // (its glyph ends on the card's margin)
            .opacity(hovering && !behind ? 1 : 0)
            .allowsHitTesting(hovering && !behind)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .background(session.status == .waiting ? RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Callout.needsYou) : nil)
        .modifier(Surface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
        .offset(x: drag)
        .opacity(1 - Double(min(drag / 160, 0.6)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.onOpen?(item) }
        .pointer(.pointingHand)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.onOpen?(item) }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged {
                    drag = max(0, $0.translation.width)
                    Pointer.hold($0.translation.width > 70 ? .disappearingItem : .closedHand)
                }
                .onEnded { value in
                    Pointer.letGo()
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

    var body: some View {
        HStack(spacing: Metrics.symbolGap) {
            // (A tile, not a disc: in the closed strip a disc would read as one more session. Violet
            // and solid, as the icon of a session that needs you is.)
            Tile(filled: true).overlay(
                Image(systemName: "bell.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.2), radius: 0, x: 0, y: 1)
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(count == 1 ? "1 session needs you" : "\(count) sessions need you")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text("\(session.shownTitle) · \(session.elapsed(at: ctx.date))")
                        .font(.system(size: 11))
                        .ink(.quiet)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .besideIcons()
            Spacer(minLength: 0)
            Button(action: action) {
                Text("Jump")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 56, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.violetFill))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointer(.pointingHand, menu: true)
        }
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.card)
        .background(RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous).fill(Theme.card).opacity(bare ? 0 : 1))
        .clipShape(RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous))
    }
}

/// Shown while "Watch Claude desktop chats" is on but macOS hasn't allowed Accessibility yet.
struct PermissionCard: View {
    /// Only the icon will show (side strip, closed): no plate behind it.
    var bare = false
    var symbol = "hand.raised"
    /// The symbol's colour: violet when it asks something of you.
    var tint: Ink = .needsYou
    var title = "Allow watching the Claude app"
    var detail = "Turn on Juggle in Accessibility"
    var button = "Open"
    let action: () -> Void

    var body: some View {
        HStack(spacing: Metrics.symbolGap) {
            Tile().overlay(
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(tint.colour)
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11))
                    .ink(.quiet)
                    .lineLimit(1)
            }
            .besideIcons()
            Spacer(minLength: 0)
            Button(action: action) {
                Text(button)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 56, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.violetFill))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointer(.pointingHand, menu: true)
            .accessibilityLabel(Text(button.trimmingCharacters(in: CharacterSet(charactersIn: "\u{2026}"))))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(title))
        .padding(.horizontal, Metrics.inner)
        .frame(height: Metrics.card)
        .background(RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous).fill(Theme.card).opacity(bare ? 0 : 1))
    }
}

/// The orange dot of a session that changed since you last went to it, on its icon's top right. A gap
/// is cut out of the icon around it, so the dot stands clear on any surface. (Cut by masking the icon:
/// a gap blended out of the icon would show the glass's own lighter layer through it, a pale ring.)
struct UnseenMark: ViewModifier {
    let shown: Bool

    func body(content: Content) -> some View {
        content
            .mask { Notch(cut: shown).fill(style: FillStyle(eoFill: true)) }
            .overlay(alignment: .topTrailing) {
                Circle().fill(Theme.claude).frame(width: 8, height: 8).offset(x: 0.5, y: -0.5)
                    .scaleEffect(shown ? 1 : 0.4)
                    .opacity(shown ? 1 : 0)
            }
            .animation(PanelController.reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: shown)
    }

    /// Everything round the icon (with room for its shadow), less the 12 pt circle round the dot.
    private struct Notch: Shape {
        var cut: Bool
        func path(in rect: CGRect) -> Path {
            var path = Path(rect.insetBy(dx: -16, dy: -16))
            if cut { path.addEllipse(in: CGRect(x: rect.maxX - 9.5, y: rect.minY - 2.5, width: 12, height: 12)) }
            return path
        }
    }
}

/// A short quiet line: what parts one run of icons from the next in the closed strip.
struct Hairline: View {
    static let width: CGFloat = 24
    var body: some View {
        Capsule().fill(Color.white.opacity(0.16)).frame(width: Self.width, height: 1)
    }
}

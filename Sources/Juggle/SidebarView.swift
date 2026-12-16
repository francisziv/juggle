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

/// The list's own window: the list while it's open, nothing (and nothing animating) while it's closed.
struct ListWindowView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        ZStack {
            if controller.expanded { SessionList(store: store, controller: controller) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The closed widget: drag it anywhere, hover it to open the list.
/// It juggles one ball per working session and counts the sessions that changed unseen.
struct WidgetButton: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController
    @State private var pulse = false

    var body: some View {
        let needsYou = store.waitingCount > 0
        ZStack {
            Circle().fill(Theme.panel)
            Circle().strokeBorder(needsYou ? Theme.violet : Theme.ring, lineWidth: needsYou ? 2 : 1)
                .opacity(needsYou && pulse ? 0.35 : 1)
                .animation(needsYou ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: pulse)
            JuggleMark(working: store.thinkingCount)
                .frame(width: 46, height: 46)
        }
        .frame(width: Metrics.circle, height: Metrics.circle)
        .overlay(alignment: .topTrailing) {
            if store.unseenCount > 0 { CountBadge(count: store.unseenCount) }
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
    }
}

/// How many sessions changed without the user going to them.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 4)
            .frame(minWidth: 17, minHeight: 17)
            .background(Capsule().fill(Theme.claude))
            .overlay(Capsule().strokeBorder(Theme.panel, lineWidth: 1.5))
    }
}

struct WidgetMenu: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        Button("Clear finished sessions") { store.clearDone() }
        Button("Hide Juggle (⌃⌥J)") { controller.toggleVisibility() }
        Toggle("Watch Claude desktop chats (beta)", isOn: $store.watchDesktop)
        Button("Save Claude app debug snapshot") { store.saveDesktopDebugSnapshot() }
        Divider()
        Button("Quit Juggle") { NSApp.terminate(nil) }
    }
}

/// The open list: every session of the last 72 hours, grouped by where it lives and by account.
struct SessionList: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        let groups = store.groups
        VStack(alignment: .leading, spacing: 0) {
            header
            SearchBox(query: $store.query)
                .padding(.horizontal, 12)
                .frame(height: Metrics.search, alignment: .top)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        // The list keeps its height while you search, so an empty result shows in place.
                        VStack(spacing: 6) {
                            if !store.query.isEmpty {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18, weight: .medium))
                            }
                            Text(store.query.isEmpty ? "No sessions in the last 72 hours" : "No results found")
                                .font(.system(size: 12))
                        }
                        .foregroundColor(Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: controller.scrollHeight, maxHeight: controller.scrollHeight)
                    }
                    ForEach(groups) { group in
                        Text(group.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Theme.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 5)
                            .frame(maxWidth: .infinity, minHeight: Metrics.groupLabel, maxHeight: Metrics.groupLabel,
                                   alignment: .bottomLeading)
                        VStack(spacing: Metrics.rowSpacing) {
                            ForEach(group.sessions) { session in
                                SessionRow(session: session,
                                           action: { store.jump(to: session) },
                                           onClose: { store.remove(session.id) })
                                .contextMenu {
                                    Button("Remove from list") { store.remove(session.id) }
                                    WidgetMenu(store: store, controller: controller)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            .frame(height: controller.scrollHeight)

            if let waiting = store.firstWaiting {
                WaitingCard(session: waiting, count: store.waitingCount) {
                    store.jump(to: waiting)
                }
                .padding(.horizontal, 8)
                .padding(.top, Metrics.cardTop)
            }

            if store.desktopNeedsPermission {
                PermissionCard { store.requestDesktopPermission() }
                    .padding(.horizontal, 8)
                    .padding(.top, Metrics.cardTop)
            }
        }
        .padding(.vertical, Metrics.padding)
        .frame(width: Metrics.listWidth)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.ring.opacity(0.7), lineWidth: 1))
        .contextMenu { WidgetMenu(store: store, controller: controller) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.raised)
                .frame(width: 36, height: 36)
                .overlay(JuggleMark(working: store.thinkingCount).frame(width: 34, height: 34))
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
            Text("\(store.sessions.count) · 72 h")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.chipText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
        }
        .padding(.horizontal, 13)
        .frame(height: Metrics.header)
    }
}

/// Filters the list as you type. Esc clears it.
struct SearchBox: View {
    @Binding var query: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.secondary)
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
                .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
    }
}

/// The Juggle mark: balls on the figure-eight path of a juggler's cascade.
/// While sessions are working, one ball per working session travels along it.
/// When nothing is working, it is the plain logo: three balls at rest.
struct JuggleMark: View {
    /// How many sessions are working right now.
    var working: Int

    var body: some View {
        let active = working > 0
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { timeline in
            Canvas { context, size in
                let w = size.width, h = size.height
                let reach = w * 0.37
                // A lemniscate, a little taller than the classic one so the loops read at small sizes.
                func point(_ u: Double) -> CGPoint {
                    let s = sin(u), c = cos(u), d = 1 + s * s
                    return CGPoint(x: w / 2 + reach * c / d, y: h / 2 + reach * 1.7 * s * c / d)
                }
                var track = Path()
                for i in 0...72 {
                    let p = point(Double(i) / 72 * 2 * .pi)
                    if i == 0 { track.move(to: p) } else { track.addLine(to: p) }
                }
                track.closeSubpath()
                context.stroke(
                    track,
                    with: .linearGradient(Gradient(colors: [Theme.violet, Theme.claude]),
                                          startPoint: CGPoint(x: 0, y: h / 2), endPoint: CGPoint(x: w, y: h / 2)),
                    style: StrokeStyle(lineWidth: max(w * 0.06, 1.4), lineCap: .round, lineJoin: .round)
                )

                let phase = active ? timeline.date.timeIntervalSinceReferenceDate * 1.8 : 0.62
                // Up to 8 balls are drawn; past that they would be too small to count anyway.
                let count = active ? min(working, 8) : 3
                let colors: [Color] = [.white, Theme.violetLight, Theme.claude]
                // Balls get smaller as they get more numerous, so they don't touch on the path.
                let radius = w * (count <= 3 ? 0.085 : max(0.045, 0.27 / CGFloat(count)))
                for i in 0..<count {
                    let p = point(phase + Double(i) / Double(count) * 2 * .pi)
                    func disc(_ r: CGFloat) -> Path {
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                    }
                    context.fill(disc(radius + max(w * 0.035, 1)), with: .color(Theme.raised)) // lifts the ball off the path
                    context.fill(disc(radius), with: .color(colors[i % colors.count]))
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
    let action: () -> Void
    let onClose: () -> Void
    @State private var hovering = false
    @State private var hoveringClose = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 12) {
                    StatusDot(status: session.status)
                        .id(session.status) // restart the animation when the status changes
                    SessionText(session: session)
                    Spacer(minLength: 0)
                    if session.unseen {
                        Circle()
                            .fill(Theme.claude)
                            .frame(width: 8, height: 8)
                            .help("Changed since you last went to it")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(hoveringClose ? .white : Theme.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(hoveringClose ? Theme.ring : Color.clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0) // only while the mouse is on the row
            .onHover { hoveringClose = $0 }
            .help("Remove from list")
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .frame(height: Metrics.row)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.title)
                .font(.system(size: 13, weight: session.unseen ? .bold : .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(subtitle(at: ctx.date))
                    .font(.system(size: 11))
                    .foregroundColor(statusColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func subtitle(at date: Date) -> String {
        var parts = [extra ?? session.status.label, session.elapsed(at: date)]
        if !session.project.isEmpty { parts.append(session.project) }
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
    @State private var animate = false

    var body: some View {
        ZStack {
            switch status {
            case .thinking:
                Circle().fill(Theme.raised)
                ClaudeSpark().frame(width: 20, height: 20)
            case .waiting:
                Circle()
                    .fill(Theme.violet.opacity(0.45))
                    .scaleEffect(animate ? 1.45 : 1)
                    .opacity(animate ? 0 : 1)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: animate)
                Circle().fill(Theme.violet)
                Text("?")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
            case .done:
                // Quiet on purpose: most of a 72-hour list is finished sessions.
                Circle().fill(Theme.raised)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Theme.secondary)
            }
        }
        .frame(width: 36, height: 36)
        .onAppear { animate = true }
    }
}

/// The brief pop-up next to the closed widget: the line of the session that just stopped, and why.
struct ToastView: View {
    @ObservedObject var model: ToastModel

    var body: some View {
        ZStack {
            if let session = model.session {
                HStack(spacing: 12) {
                    StatusDot(status: session.status)
                        .id(session.status)
                    SessionText(session: session, extra: model.text)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(session.status == .waiting ? Theme.violet : Theme.ring, lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WaitingCard: View {
    let session: Session
    let count: Int
    let action: () -> Void
    @State private var animate = false

    var body: some View {
        HStack(spacing: 12) {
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
            .frame(width: 36, height: 36)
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
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.violet))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .frame(height: Metrics.card)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Shown while "Watch Claude desktop chats" is on but macOS hasn't allowed Accessibility yet.
struct PermissionCard: View {
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.raised)
                Image(systemName: "hand.raised")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.violetLight)
            }
            .frame(width: 36, height: 36)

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
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.violet))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .frame(height: Metrics.card)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
    }
}

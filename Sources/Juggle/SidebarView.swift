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

struct SidebarView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: PanelController

    var body: some View {
        let expanded = controller.expanded
        VStack(alignment: .leading, spacing: 0) {
            header

            Text("Live sessions")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.secondary)
                .padding(.horizontal, 20)
                .frame(height: Metrics.sectionLabel, alignment: .leading)
                .opacity(expanded ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: expanded)

            ScrollView(.vertical, showsIndicators: false) { // scrolls only when the list is taller than the screen
            VStack(spacing: Metrics.rowSpacing) {
                if store.sessions.isEmpty {
                    Text("No live sessions right now")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.secondary)
                        .opacity(expanded ? 1 : 0)
                        .frame(maxWidth: .infinity, minHeight: Metrics.row, maxHeight: Metrics.row, alignment: .leading)
                        .padding(.horizontal, 12)
                }
                ForEach(store.sessions) { session in
                    SessionRow(session: session,
                               action: { store.jump(to: session) },
                               onClose: { store.remove(session.id) })
                    .contextMenu {
                        Button("Remove from list") { store.remove(session.id) }
                        Button("Clear finished sessions") { store.clearDone() }
                        Button("Hide panel (⌃⌥J)") { controller.toggleVisibility() }
                        Toggle("Watch Claude desktop chats (beta)", isOn: $store.watchDesktop)
                        Button("Save Claude app debug snapshot") { store.saveDesktopDebugSnapshot() }
                        Divider()
                        Button("Quit Juggle") { NSApp.terminate(nil) }
                    }
                }
            }
            .padding(.horizontal, 8)
            }
            .layoutPriority(1)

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

            Spacer(minLength: 0)
        }
        .padding(.vertical, Metrics.padding)
        // The content is always full width; the window shows only its left strip until hovered.
        .frame(width: Metrics.expandedWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
        .clipShape(LeftRoundedRect(radius: 24))
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contextMenu {
            Button("Clear finished sessions") { store.clearDone() }
            Button("Hide panel (⌃⌥J)") { controller.toggleVisibility() }
            Toggle("Watch Claude desktop chats (beta)", isOn: $store.watchDesktop)
            Button("Save Claude app debug snapshot") { store.saveDesktopDebugSnapshot() }
            Divider()
            Button("Quit Juggle") { NSApp.terminate(nil) }
        }
    }

    /// Drag the header to move the panel to another screen; click it to open or close.
    private var header: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.raised)
                .frame(width: 36, height: 36)
                .overlay(JuggleLogo())
            Text("Sessions")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
            Spacer(minLength: 0)
            Text("\(store.sessions.count) live")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.chipText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
        }
        .padding(.horizontal, 13)
        .frame(height: Metrics.header)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { _ in controller.dragChanged() }
                .onEnded { _ in controller.dragEnded() }
                .exclusively(before: TapGesture().onEnded { controller.toggle() })
        )
        .onHover { inside in
            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
        }
    }
}

/// Rounded on the left only: the right side sits flush against the screen edge.
struct LeftRoundedRect: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r,
                 startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The Juggle mark: four balls, the rounded paths they travel between them, two opposite balls in violet.
struct JuggleLogo: View {
    private let topLeft = CGPoint(x: 10.22, y: 10.22)
    private let topRight = CGPoint(x: 25.78, y: 10.22)
    private let bottomRight = CGPoint(x: 25.78, y: 25.78)
    private let bottomLeft = CGPoint(x: 10.22, y: 25.78)

    var body: some View {
        ZStack {
            Path { p in
                // Sides, bowed outward.
                p.move(to: topLeft)
                p.addQuadCurve(to: topRight, control: CGPoint(x: 18, y: 7.22))
                p.addQuadCurve(to: bottomRight, control: CGPoint(x: 28.78, y: 18))
                p.addQuadCurve(to: bottomLeft, control: CGPoint(x: 18, y: 28.78))
                p.addQuadCurve(to: topLeft, control: CGPoint(x: 7.22, y: 18))
                // Crossing throws.
                p.move(to: topRight)
                p.addQuadCurve(to: bottomLeft, control: CGPoint(x: 16.59, y: 16.59))
                p.move(to: bottomRight)
                p.addQuadCurve(to: topLeft, control: CGPoint(x: 19.41, y: 16.59))
            }
            .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

            ball(.white, at: topLeft)
            ball(Theme.violet, at: topRight)
            ball(.white, at: bottomRight)
            ball(Theme.violet, at: bottomLeft)
        }
        .frame(width: 36, height: 36)
    }

    private func ball(_ color: Color, at point: CGPoint) -> some View {
        Circle().fill(color).frame(width: 6, height: 6).position(point)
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
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        HStack(spacing: 8) {
                            Text(session.sourceLabel)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(Theme.chipText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(session.status == .waiting ? Color.white.opacity(0.14) : Theme.chip))
                            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                                Text(session.note ?? "\(session.status.label) · \(session.elapsed(at: ctx.date))")
                                    .font(.system(size: 11))
                                    .foregroundColor(statusColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Close: sits at the far right, so it only shows once the panel slides out.
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(hoveringClose ? .white : Theme.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(hoveringClose ? Theme.ring : Color.clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0.45)
            .onHover { hoveringClose = $0 }
            .help("Remove from list")
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .frame(height: Metrics.row)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering = $0 }
        .help("\(session.title) · \(session.project)")
    }

    private var statusColor: Color {
        switch session.status {
        case .thinking: return Theme.violetText
        case .waiting: return .white
        case .done: return Theme.secondary
        }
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

/// One symbol per status: spinner = thinking, "?" = needs you, check = done.
struct StatusDot: View {
    let status: SessionStatus
    @State private var animate = false

    var body: some View {
        ZStack {
            switch status {
            case .thinking:
                Circle().fill(Theme.raised)
                Circle().stroke(Theme.ring, lineWidth: 2.4).frame(width: 13, height: 13)
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(Theme.violetLight, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .frame(width: 13, height: 13)
                    .rotationEffect(.degrees(animate ? 360 : 0))
                    .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: animate)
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
                Circle().fill(Color.white)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.panel)
            }
        }
        .frame(width: 36, height: 36)
        .onAppear { animate = true }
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

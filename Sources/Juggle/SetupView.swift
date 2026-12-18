import SwiftUI

/// What the "Set Up Juggle" window shows (spec §7.2): the mark and title with the progress, the three rows,
/// and a footer with Done. Drawn from plain values, so `SetupShots` can draw every state off screen.
struct SetupView: View {
    let rows: [SetupRow]
    var installedHooks = false
    var perform: (SetupStep) -> Void = { _ in }
    var showSteps: () -> Void = {}
    var done: () -> Void = {}
    /// Made of Liquid Glass (where there is such a thing); off for a picture drawn off screen, where glass can't be.
    var glass = Theme.glassAvailable
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 480
    static let padding: CGFloat = 28

    var body: some View {
        let progress = SetupWording.progress(rows)
        let fade = Animation.easeInOut(duration: reduceMotion ? 0.15 : 0.18)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                SetupMarkTile()
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(SetupWording.title)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.white)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        Text(progress.text)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .ink(.quiet)
                    }
                    Text(SetupWording.subtitle(rows))
                        .font(.system(size: 13))
                        .ink(.quiet)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(SetupWording.subtitle(rows))
                        .transition(.opacity)
                }
            }
            .animation(fade, value: progress.ready)

            VStack(spacing: 8) {
                ForEach(rows) { row in
                    SetupRowView(row: row, perform: { perform(row.step) }, showSteps: showSteps)
                }
            }
            .padding(.top, 22)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.top, 20)

            HStack {
                Text(installedHooks ? SetupWording.installedNote : SetupWording.reopenNote)
                    .font(.system(size: 11))
                    .ink(.quiet)
                    .lineLimit(1)
                    .id(installedHooks)
                    .transition(.opacity)
                Spacer(minLength: 12)
                SetupButton(title: "Done", prominent: progress.ready, action: done)
                    .keyboardShortcut(.defaultAction)
            }
            .animation(fade, value: installedHooks)
            .padding(.top, 16)
        }
        .padding(.horizontal, Self.padding)
        // (Below the window's close button, which sits on the content: the title bar is see-through.)
        .padding(.top, 36)
        .padding(.bottom, 24)
        .frame(width: Self.width)
        .modifier(SetupSurface(glass: glass))
        .environment(\.colorScheme, .dark)
    }
}

/// What the window is made of: Juggle's tinted glass (its night veil and sheen) where there is Liquid Glass; else
/// the sheen on the window's solid panel colour.
private struct SetupSurface: ViewModifier {
    let glass: Bool

    func body(content: Content) -> some View {
        if glass {
            content.juggleGlass(in: Rectangle())
        } else {
            content.background(Theme.glassSheen)
        }
    }
}

/// The header's mark: Juggle's knot with one ball going round, on the tile the rows' icons use, at 48 pt.
private struct SetupMarkTile: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape.fill(LinearGradient(colors: [Theme.violetText.opacity(0.16), Theme.violetText.opacity(0.06)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom),
                                        lineWidth: 1))
            .frame(width: 48, height: 48)
            .overlay(JuggleMark(working: 1).frame(width: 44, height: 44))
            .accessibilityHidden(true)
    }
}

/// One row: its bead, title (with "Optional"), what stands, and its action.
struct SetupRowView: View {
    let row: SetupRow
    var perform: () -> Void = {}
    var showSteps: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick: CGFloat = 1

    var body: some View {
        let fade = Animation.easeInOut(duration: reduceMotion ? 0.15 : 0.18)
        HStack(spacing: 12) {
            SetupBead(state: row.state, symbol: row.symbol)
                .scaleEffect(tick)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(row.title).font(.system(size: 13, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    if row.optional {
                        Text("Optional")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Theme.chipText)
                            .padding(.horizontal, 6)
                            .frame(height: 16)
                            .background(Capsule().fill(Theme.raised))
                    }
                }
                Text(row.detail)
                    .font(.system(size: 11))
                    .ink(.quiet)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .id(row.detail)
                    .transition(.opacity)
                if let ask = row.ask {
                    Self.code(ask)
                        .font(.system(size: 11, weight: .medium))
                        .ink(.ask)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            .animation(fade, value: row.detail)
            .animation(fade, value: row.ask)
            Spacer(minLength: 8)
            trailing
                .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.2), value: row.button)
        }
        .padding(.horizontal, 14)
        .frame(height: row.ask == nil ? 64 : 80)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .opacity(row.state == .notApplicable ? 0.55 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(row.title))
        .accessibilityValue(Text(row.state == .done ? "Done. \(row.detail)" : row.detail))
        .onChange(of: row.state) { state in
            // The tick springs in (0.85 → 1); with Reduce Motion it only crossfades.
            guard state == .done, !reduceMotion else { return }
            tick = 0.85
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) { tick = 1 }
        }
    }

    @ViewBuilder private var trailing: some View {
        if let button = row.button {
            SetupButton(title: button, busy: row.busy, action: perform)
                .transition(.opacity)
        } else if row.spinner {
            HStack(spacing: 10) {
                if row.showSteps {
                    Button(action: showSteps) {
                        Text("Show Steps").font(.system(size: 12, weight: .medium)).ink(.quiet)
                    }
                    .buttonStyle(.plain)
                }
                SetupSpinner()
            }
            .transition(.opacity)
        }
    }

    /// Text with `code` set in 11 pt monospace.
    static func code(_ s: String) -> Text {
        s.split(separator: "`", omittingEmptySubsequences: false).enumerated().reduce(Text("")) { text, part in
            text + (part.offset % 2 == 1
                    ? Text(part.element).font(.system(size: 11, weight: .medium, design: .monospaced))
                    : Text(part.element))
        }
    }
}

/// A row's round icon: its symbol while not done, a bright check once done, a dash where it does not apply.
private struct SetupBead: View {
    let state: SetupRow.State
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch state {
            case .done:
                ZStack {
                    Circle().fill(Color.white.opacity(0.22))
                    Circle().strokeBorder(Color.white.opacity(0.30), lineWidth: 1)
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                }
                .transition(.opacity)
            case .notApplicable:
                ZStack {
                    Circle().fill(Color.white.opacity(0.06))
                    Image(systemName: "minus").font(.system(size: 11.5, weight: .bold)).foregroundColor(.white.opacity(0.6))
                }
                .transition(.opacity)
            case .todo, .working:
                ZStack {
                    Circle().fill(Color.white.opacity(0.06))
                    Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).ink(.needsYou)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.18), value: state)
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

/// Every button in the window: the `PermissionCard` button's shape (radius 8, 28 tall), at least 72 wide.
/// Violet for a row's action (it is yours to take); Done is quiet until all that applies is ready.
struct SetupButton: View {
    let title: String
    var prominent = true
    /// Its work is under way: a spinner in place of the title, at the same width.
    var busy = false
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).opacity(busy ? 0 : 1)
                if busy { SetupSpinner() }
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 72)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(prominent ? Theme.violetFill : Theme.raised))
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.2), value: prominent)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!busy) // (not .disabled: that would dim the violet)
        .fixedSize()
        .accessibilityLabel(Text(title.trimmingCharacters(in: CharacterSet(charactersIn: "\u{2026}"))))
    }
}

/// A small spinner: eight ticks, the bright one stepping round (as the system's does, which can't be drawn
/// off screen).
struct SetupSpinner: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 10)) { timeline in
            let step = Int(timeline.date.timeIntervalSinceReferenceDate * 10) % 8
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    Capsule()
                        .fill(Color.white.opacity(0.15 + 0.85 * Double((i - step + 8) % 8) / 7))
                        .frame(width: 1.8, height: 4)
                        .offset(y: -4)
                        .rotationEffect(.degrees(Double(i) * 45))
                }
            }
        }
        .frame(width: 13, height: 13)
        .accessibilityLabel("Working")
    }
}

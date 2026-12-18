import AppKit
import SwiftUI
import XCTest
@testable import Juggle

/// Draws the "Set Up Juggle" window off screen in each state its design shows, from its own views, to check
/// them against the design's pictures. Made-up folders only. Run with
/// `JUGGLE_SHOTS=1 JUGGLE_SHOTS_OUT=<folder> swift test --filter SetupShots`; an ordinary `swift test` skips it.
///
/// The window's title bar (its close button) is the system's own and can't be drawn off screen: it is sketched.
final class SetupShots: XCTestCase {
    private var out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("juggle-shots")

    override func setUpWithError() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["JUGGLE_SHOTS"] == "1", "set JUGGLE_SHOTS=1 to draw the checklist")
        if let folder = env["JUGGLE_SHOTS_OUT"], !folder.isEmpty { out = URL(fileURLWithPath: folder) }
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    private let now = Date()

    private func facts(_ build: (inout SetupFacts) -> Void) -> SetupFacts {
        var f = SetupFacts(home: "/Users/you", now: now)
        f.hooks.folders = [("/Users/you/.claude", .missing), ("/Users/you/.claude-work", .missing)]
        build(&f)
        return f
    }

    @MainActor private func save(_ view: some View, _ name: String) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: out.appendingPathComponent(name))
    }

    @MainActor func testChecklist() throws {
        let first = SetupWording.rows(facts { _ in })
        try save(Scene(rows: first), "checklist-first-launch.png")

        let mixed = SetupWording.rows(facts { f in
            f.hooks.folders = [("/Users/you/.claude", .added), ("/Users/you/.claude-work", .added)]
            f.hooks.codexAwaitingApproval = true
            f.chrome.waitingSince = now
        })
        try save(Scene(rows: mixed), "checklist-mixed-dark-mac.png")
        // On a light Mac it stays Juggle-dark (forced darkAqua); only the desktop behind it changes.
        try save(Scene(rows: mixed, lightMac: true), "checklist-mixed-light-mac.png")

        let allSet = SetupWording.rows(facts { f in
            f.hooks.folders = [("/Users/you/.claude", .added), ("/Users/you/.claude-work", .added)]
            f.desktop.trusted = true
            f.desktop.watching = true
            f.chrome.installed = false
        })
        try save(Scene(rows: allSet), "checklist-all-set.png")

        let hooks: [(String, SetupFacts, Bool)] = [
            ("Not added (first launch)", facts { _ in }, false),
            ("Install clicked: the spinner inside the button, same width", facts { $0.hooks.installing = true }, false),
            ("Done: the tick, and the footer's note until the window closes",
             facts { $0.hooks.folders = [("/Users/you/.claude", .added), ("/Users/you/.claude-work", .added)] }, true),
            ("A settings.json that isn't valid JSON: left alone, and said so",
             facts { $0.hooks.folders = [("/Users/you/.claude", .added), ("/Users/you/.claude-work", .unreadable)] }, false),
            ("Claude Code updated since: the newer events it knows are offered",
             facts { $0.hooks.folders = [("/Users/you/.claude", .added), ("/Users/you/.claude-work", .outdated)] }, false),
            ("Codex installed since: its hook is offered (the tick is Claude Code's)",
             facts { f in
                 f.hooks.folders = [("/Users/you/.claude", .added), ("/Users/you/.claude-work", .added)]
                 f.hooks.codexMissing = true
             }, false),
        ]
        try save(HookStates(states: hooks.map { ($0.0, SetupWording.hooksRow($0.1), $0.2) }), "checklist-hooks-states.png")
    }

    /// The window on a dark (or light) desktop, its title bar sketched. Where there is Liquid Glass the window is
    /// glass: what is behind it shows through, blurred, under Juggle's night veil (simulated as the README's
    /// pictures do: real glass can't be drawn off screen). Before, it is the solid panel.
    private struct Scene: View {
        let rows: [SetupRow]
        var lightMac = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            let size = CGSize(width: SetupView.width + 160, height: 529)
            ZStack(alignment: .topLeading) {
                Desktop(light: lightMac).frame(width: size.width, height: size.height)
                SetupView(rows: rows, glass: false)
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: 0xFF5F57)).frame(width: 12, height: 12)
                            Circle().fill(Color.white.opacity(0.18)).frame(width: 12, height: 12)
                            Circle().fill(Color.white.opacity(0.18)).frame(width: 12, height: 12)
                        }
                        .padding(14)
                    }
                    .background {
                        if Theme.glassAvailable {
                            // The desktop behind the window, blurred, under Juggle's night veil.
                            ZStack(alignment: .topLeading) {
                                Desktop(light: lightMac).frame(width: size.width, height: size.height)
                                    .offset(x: -80, y: -44).blur(radius: 26)
                                Theme.glassDim
                            }
                        } else {
                            Theme.panel
                        }
                    }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 12)
                    .padding(.leading, 80).padding(.top, 44)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
    }

    /// A desktop: a soft gradient with a document window to the right, part of it behind the Set Up window.
    private struct Desktop: View {
        let light: Bool

        var body: some View {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: light ? [Color(hex: 0xE4DDF5), Color(hex: 0xF4F2F8), Color(hex: 0xEDE3E6)]
                                   : [Color(hex: 0x2A1F4A), Color(hex: 0x15111F), Color(hex: 0x2B1A22)],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(light ? Color.white : Color(hex: 0x24222C))
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(0..<14, id: \.self) { i in
                                Capsule().fill(light ? Color(hex: 0xC9CBD3) : Color(hex: 0x4A4658))
                                    .frame(width: [180, 120, 260, 150, 210, 90, 240, 170, 130, 250, 160, 110, 200, 140][i], height: 8)
                            }
                        }
                        .padding(.top, 90).padding(.leading, 300)
                    }
                    .frame(width: 600, height: 460)
                    .offset(x: 64, y: 44)
            }
        }
    }

    /// The hooks row through its states.
    private struct HookStates: View {
        let states: [(String, SetupRow, Bool)]

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                Text("The hooks row, step by step").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                ForEach(states.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(states[i].0).font(.system(size: 11, weight: .medium)).foregroundColor(Theme.secondary)
                        SetupRowView(row: states[i].1)
                        if states[i].2 {
                            HStack {
                                Text(SetupWording.installedNote).font(.system(size: 11)).ink(.quiet)
                                Spacer()
                                SetupButton(title: "Done", prominent: false)
                            }
                            .padding(.top, 6)
                        }
                    }
                    .frame(width: 424)
                }
            }
            .padding(28)
            .background(Theme.panel)
        }
    }
}

import AppKit
import SwiftUI
import XCTest
@testable import Juggle

/// Pictures of the round widget's resting balls and the menu bar badge, drawn off screen from Juggle's own drawing
/// code, to compare with the design's mockups. Made-up sessions only. Run:
/// `JUGGLE_SHOTS=1 JUGGLE_SHOTS_OUT=<folder> swift test --filter WidgetShots` (an ordinary `swift test` skips it).
final class WidgetShots: XCTestCase {
    private var out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("juggle-widget-shots")

    override func setUpWithError() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["JUGGLE_SHOTS"] == "1", "set JUGGLE_SHOTS=1 to draw the widget's pictures")
        if let folder = env["JUGGLE_SHOTS_OUT"] { out = URL(fileURLWithPath: folder) }
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    @MainActor private func save(_ view: some View, _ name: String, scheme: ColorScheme = .dark) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: out.appendingPathComponent(name))
    }

    private static func working(_ n: Int) -> [BallSession] { (0..<n).map { BallSession(id: "w\($0)", status: .thinking, since: 0) } }
    private static func waiting(_ n: Int) -> [BallSession] { (0..<n).map { BallSession(id: "n\($0)", status: .waiting, since: Double($0)) } }

    /// A wall-clock time whose knot time is `markTime` (the mockups give knot times).
    private static func wall(_ markTime: Double) -> Double { markTime / 0.85 }

    /// The widget as it stands with these sessions, at the mockups' moment (knot time 2.0).
    private static func still(_ juggling: Int, _ resting: Int, unseen: Int = 0) -> ShotWidget {
        let motion = WidgetMotion()
        motion.update(working(juggling) + waiting(resting), now: 0, reduceMotion: false)
        return ShotWidget(frame: motion.frame(at: 0, markTime: 2.0), markTime: 2.0, unseen: unseen)
    }

    /// Four working; the mint one (colour 3: the third session, as violet comes last) comes to need you at knot
    /// time 6.45, as in the mockups.
    private static func fall(after seconds: Double) -> ShotWidget {
        let start = wall(6.45)
        let motion = WidgetMotion()
        motion.update(working(4), now: start - 10, reduceMotion: false)
        XCTAssertEqual(motion.palette["w2"], 3)
        var sessions = working(4)
        sessions[2] = BallSession(id: "w2", status: .waiting, since: start)
        motion.update(sessions, now: start, reduceMotion: false)
        let t = start + seconds
        let markTime = WidgetMotion.markTime(t, reduceMotion: false)
        return ShotWidget(frame: motion.frame(at: t, markTime: markTime), markTime: markTime)
    }

    @MainActor func testWidgetFall() throws {
        let moments = [0, 0.17, 0.44, 0.70, 3.0]
        for (i, dt) in moments.enumerated() where i > 0 && i < 4 {
            try save(Sheet { Self.fall(after: dt).scaled(4); Caption(String(format: "%.2f s", dt)) }, "widget-fall-\(i).png")
        }
        try save(Sheet { HStack(alignment: .top, spacing: 8) {
            ForEach(moments, id: \.self) { dt in
                VStack(spacing: 8) { Self.fall(after: dt).scaled(3); Caption(String(format: "%.2f s", dt)) }
            }
        } }, "widget-fall-filmstrip.png")
    }

    @MainActor func testWidgetResting() throws {
        let cases: [(String, Int, Int)] = [("3 working, none waiting", 3, 0), ("2 working, 1 needs you", 2, 1),
                                           ("1 working, 2 need you", 1, 2), ("0 working, 3 need you", 0, 3),
                                           ("4 working, 5 need you (3 rest)", 4, 5)]
        try save(Sheet {
            HStack(alignment: .top, spacing: 18) {
                ForEach(cases, id: \.0) { c in
                    VStack(spacing: 10) {
                        Self.still(c.1, c.2).scaled(3)
                        Caption(c.0)
                        Self.still(c.1, c.2).scaled(1)
                    }
                    .frame(width: 210)
                }
            }
            Self.still(0, 3).scaled(8)
                .frame(width: 520, height: 150, alignment: .bottom).offset(y: 46)
                .frame(width: 520, height: 150).clipped()
        }, "widget-resting-counts.png")
        for light in [false, true] {
            try save(HStack(spacing: 30) {
                Self.still(2, 1, unseen: 2).scaled(1)
                Self.still(2, 1).scaled(4)
            }
            .padding(30)
            .background(light ? Color.white : Color(hex: 0x1B1E27)), "widget-resting-\(light ? "light" : "dark")-backdrop.png")
        }
    }

    /// The live view (its timeline paused, nothing moving), beside the same state drawn from one frame.
    @MainActor func testLiveView() throws {
        let motion = WidgetMotion()
        motion.update(Self.waiting(2), now: Date().timeIntervalSinceReferenceDate, reduceMotion: false)
        let live = ZStack {
            Circle().fill(Theme.glassDim)
            Circle().fill(Theme.glassSheen)
            WidgetFace(motion: motion)
        }
        .frame(width: Metrics.circle, height: Metrics.circle)
        try save(Sheet { HStack(spacing: 20) { live.scaleEffect(4).frame(width: 288, height: 288); Self.still(0, 2).scaled(4) } },
                 "widget-live-view.png")
    }

    @MainActor func testReduceMotion() throws {
        let motion = WidgetMotion()
        motion.update(Self.working(3), now: 0, reduceMotion: true)
        motion.update(Self.working(2) + [BallSession(id: "w2", status: .waiting, since: 5)], now: 5, reduceMotion: true)
        let frames = [0.0, 5.1, 6.0].map { t -> ShotWidget in
            let before = t < 5 ? WidgetMotion() : motion
            if t < 5 { before.update(Self.working(3), now: 0, reduceMotion: true) }
            let markTime = WidgetMotion.markTime(t, reduceMotion: true)
            return ShotWidget(frame: before.frame(at: t, markTime: markTime), markTime: markTime, tails: false)
        }
        try save(Sheet { HStack(spacing: 12) { ForEach(frames.indices, id: \.self) { frames[$0].scaled(4) } } }, "widget-reduce-motion.png")
    }

    @MainActor func testMenuBar() throws {
        let counts = [0, 1, 3, 9, 12, 99]
        for light in [true, false] {
            let ink: NSColor = light ? .black : .white
            try save(VStack(alignment: .leading, spacing: 14) {
                ForEach([0, 1, 3, 12], id: \.self) { count in
                    HStack(spacing: 18) {
                        MenuBarSlice(count: count, light: light, highlighted: false)
                        MenuBarSlice(count: count, light: light, highlighted: true)
                    }
                }
            }
            .padding(22)
            .background(light ? Color(hex: 0xF3F1F6) : Color(hex: 0x16141C)), "menubar-count-\(light ? "light" : "dark").png",
            scheme: light ? .light : .dark)
            try save(VStack(alignment: .leading, spacing: 10) {
                ForEach([2.0, 1.0], id: \.self) { scale in
                    HStack(spacing: 4) {
                        ForEach(counts, id: \.self) { count in
                            let image = Self.pixels(count: count, scale: scale, tint: ink)
                            Image(nsImage: image).resizable().interpolation(.none)
                                .frame(width: image.size.width * 5, height: 80)
                                .frame(width: 172, height: 88)
                        }
                    }
                }
                HStack(spacing: 4) {
                    ForEach(counts, id: \.self) { count in
                        HStack(spacing: 14) {
                            ForEach([1.0, 2.0], id: \.self) { scale in
                                let image = Self.pixels(count: count, scale: scale, tint: ink)
                                Image(nsImage: image).resizable().interpolation(.none).frame(width: image.size.width, height: 16)
                            }
                        }
                        .frame(width: 172, height: 30)
                    }
                }
            }
            .padding(22)
            .background(light ? Color(hex: 0xEEEBF3) : Color(hex: 0x2A2433)), "menubar-badge-zoom-\(light ? "light" : "dark").png")
        }
    }

    /// The icon as pixels at a given scale (1×: what a non-Retina screen shows), tinted the way macOS tints a template.
    private static func pixels(count: Int, scale: CGFloat, tint: NSColor) -> NSImage {
        let icon = MenuBadge.icon(count: count)
        let size = icon.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return icon }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(origin: .zero, size: size))
        tint.setFill()
        NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}

/// The widget's disc with one frame of its face, as `WidgetButton` draws it (glass simulated as the README does).
private struct ShotWidget: View {
    let frame: WidgetFrame
    let markTime: Double
    var unseen = 0
    /// The juggling balls' tails (none with Reduce Motion).
    var tails = true
    var scale: CGFloat = 1

    func scaled(_ scale: CGFloat) -> ShotWidget {
        var copy = self
        copy.scale = scale
        return copy
    }

    var body: some View {
        let d = Metrics.circle
        ZStack {
            Circle().fill(Theme.glassDim)
            Circle().fill(Theme.glassSheen)
            WidgetFace.face(frame, markTime: markTime, tails: tails)
        }
        .frame(width: d, height: d)
        .overlay(alignment: .topTrailing) {
            if unseen > 0 { CountBadge(count: unseen).offset(x: 6, y: -6) }
        }
        .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
        .scaleEffect(scale)
        .frame(width: (d + 16) * scale, height: (d + 16) * scale)
    }
}

private struct Sheet<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 18) { content() }
            .padding(24)
            .background(LinearGradient(colors: [Color(hex: 0x1D1830), Color(hex: 0x141120)], startPoint: .top, endPoint: .bottom))
    }
}

private struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.chipText) }
}

/// A slice of a menu bar with the icon beside a clock.
private struct MenuBarSlice: View {
    let count: Int
    let light: Bool
    let highlighted: Bool

    var body: some View {
        let ink = light ? Color.black : Color.white
        HStack(spacing: 14) {
            Image(nsImage: MenuBadge.icon(count: count))
                .renderingMode(.template)
                .foregroundColor(ink)
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ink.opacity(highlighted ? 0.16 : 0)))
            Image(systemName: "wifi").font(.system(size: 13, weight: .medium)).foregroundColor(ink)
            Text("Fri 18 Dec  9:41").font(.system(size: 13, weight: .medium)).foregroundColor(ink).monospacedDigit()
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(LinearGradient(colors: light ? [Color(hex: 0xE4DDF0), Color(hex: 0xF4E6DD)] : [Color(hex: 0x241C3A), Color(hex: 0x2E1F22)],
                                   startPoint: .leading, endPoint: .trailing))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

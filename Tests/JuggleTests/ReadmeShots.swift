import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import Juggle

/// The README's pictures, drawn from Juggle's own views (rows, group headers, status symbols, search box,
/// mark) with example sessions: nothing from this Mac. Run `bash scripts/readme-shots.sh` after a design
/// change; an ordinary `swift test` skips this.
///
/// The off-screen renderer can't draw Liquid Glass, so the panel's glass is drawn the way Juggle builds it
/// (`Theme.glassDim`, `Theme.glassSheen`, the rim) over a blur of what is behind it.
final class ReadmeShots: XCTestCase {
    private static let out = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/images")

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["JUGGLE_SHOTS"] == "1", "set JUGGLE_SHOTS=1 to draw the README's pictures")
    }

    // MARK: - Example sessions

    private static func session(_ id: String, _ title: String, _ status: SessionStatus, minutes: Double,
                                cwd: String = "", app: String = "", source: String = "", account: String = "",
                                unseen: Bool = false, failed: Bool = false, live: LiveText? = nil) -> Session {
        let when = Date().addingTimeInterval(-minutes * 60)
        var s = Session(id: id, title: title, cwd: cwd, appBundle: app, termProgram: "", status: status,
                        since: when, lastUpdate: when)
        s.titleSource = .claude
        s.sourceOverride = source
        s.account = account
        s.unseen = unseen
        s.failed = failed
        s.live = live
        return s
    }

    private static let work = "you@work.com"
    private static let home = "you@home.com"

    static let sessions: [Session] = [
        session("a", "Migrate billing to Stripe webhooks", .waiting, minutes: 2, cwd: "~/code/billing",
                app: "com.googlecode.iterm2", account: work, live: .allow("Bash", "npm test")),
        session("b", "Add rate limiting to the public API", .thinking, minutes: 6, cwd: "~/code/api",
                app: "com.googlecode.iterm2", account: work, live: .doing("Editing", "RateLimiter.swift", file: true)),
        // ("storefront", not "web": in a list without groups it would read as the Web origin.)
        session("c", "Deploy the preview build", .done, minutes: 9, cwd: "~/code/storefront",
                app: "com.googlecode.iterm2", account: work, unseen: true, failed: true),
        session("d", "Plan a week in Lisbon", .done, minutes: 4, source: "Claude app", account: home, unseen: true),
        session("e", "Summarize the Q3 board deck", .done, minutes: 48, source: "Claude app", account: home),
        session("f", "Explain this stack trace", .thinking, minutes: 1, source: "Chrome", account: home),
        session("chatgpt-g", "Port the CSV parser to Rust", .thinking, minutes: 12, app: ChatGPTWatcher.bundleID, source: "Codex",
                live: .doing("Running", "cargo test")),
    ]

    static var groups: [SessionGroup] {
        var result: [SessionGroup] = []
        for s in sessions {
            if let last = result.last, last.label == s.groupLabel {
                result[result.count - 1] = SessionGroup(label: last.label, sessions: last.sessions + [s])
            } else {
                result.append(SessionGroup(label: s.groupLabel, sessions: [s]))
            }
        }
        return result
    }

    // MARK: - The pictures

    @MainActor func testHero() throws {
        let size = CGSize(width: 1280, height: 760)
        let panel = CGRect(x: size.width - Metrics.edge - Metrics.listWidth, y: 64, width: Metrics.listWidth, height: Self.listHeight)
        let view = ZStack(alignment: .topLeading) {
            Desktop(size: size)
            Glass(backdrop: Desktop(size: size), frame: panel, width: Metrics.listWidth)
            DemoList(closed: false).offset(x: panel.minX, y: panel.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        try write(view, "hero.jpg")
    }

    /// The card a link to the repository unfurls into (Settings › Social preview on GitHub; 1280 × 640).
    @MainActor func testSocialPreview() throws {
        let size = CGSize(width: 1280, height: 640)
        let panel = CGRect(x: size.width - 56 - Metrics.listWidth, y: (size.height - Self.listHeight) / 2,
                           width: Metrics.listWidth, height: Self.listHeight)
        let icon = try XCTUnwrap(NSImage(contentsOf: Self.out.appendingPathComponent("icon.png")))
        let view = ZStack(alignment: .topLeading) {
            Desktop(size: size, plain: true, editor: false)
            Glass(backdrop: Desktop(size: size, plain: true, editor: false), frame: panel, width: Metrics.listWidth)
            DemoList(closed: false).offset(x: panel.minX, y: panel.minY)
            VStack(alignment: .leading, spacing: 18) {
                Image(nsImage: icon).resizable().frame(width: 132, height: 132).offset(x: -14)
                Text("Juggle").font(.system(size: 88, weight: .bold)).foregroundColor(.white)
                Text("Every Claude, ChatGPT and Codex session\nyou have open, in one widget on your Mac.")
                    .font(.system(size: 30, weight: .medium)).foregroundColor(Theme.chipText).lineSpacing(4)
                Text("Claude Code · Claude app · claude.ai · ChatGPT · Codex")
                    .font(.system(size: 20, weight: .medium)).foregroundColor(Theme.secondary)
                    .padding(.top, 6)
            }
            .frame(width: 720, alignment: .leading)
            .offset(x: 72, y: 92)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        try write(view, "social-preview.jpg", scale: 1)
    }

    /// Both ways to keep Juggle, side by side, opening and closing on one loop: closed, opening, open,
    /// closing. The balls juggle all the way round (a seamless loop, see `Mark`).
    @MainActor func testModes() throws {
        let fps = 15.0
        let count = Int(Mark.loop * fps)
        var frames: [CGImage] = []
        for i in 0..<count {
            let t = Double(i) / fps
            // Closed until 1.1 s, opening for 0.5 s, open until 4.3 s, closing for 0.3 s, then closed.
            let open: Double
            switch t {
            case ..<1.1: open = 0
            case ..<1.6: open = (t - 1.1) / 0.5
            case ..<4.3: open = 1
            case ..<4.6: open = 1 - (t - 4.3) / 0.3
            default: open = 0
            }
            frames.append(try image(Modes(open: open, time: t).frame(width: Modes.size.width, height: Modes.size.height), scale: 1))
        }
        try writeGIF(frames, delays: Array(repeating: 1 / fps, count: count), "modes.gif")
    }

    /// Closed to a strip, a session that needs you says so beside its icon.
    @MainActor func testNotice() throws {
        let size = CGSize(width: 500, height: 280)
        let panel = CGRect(x: size.width - Metrics.edge - Metrics.strip, y: 24, width: Metrics.strip, height: Self.listHeight)
        let first = Self.sessions[0]
        let rowY = panel.minY + Metrics.header + Metrics.search + Metrics.groupLabel + Metrics.row / 2
        let view = ZStack(alignment: .topLeading) {
            Desktop(size: size)
            Glass(backdrop: Desktop(size: size), frame: panel, width: Metrics.strip)
            DemoList(closed: true).frame(width: Metrics.strip, alignment: .leading).clipped()
                .offset(x: panel.minX, y: panel.minY)
            Notice(session: first, text: "Needs you", backdrop: Desktop(size: size))
                .alignmentGuide(.leading) { $0[.trailing] - (panel.minX - Metrics.gap) }
                .alignmentGuide(.top) { $0[VerticalAlignment.center] - rowY }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        try write(view, "notice.jpg")
    }

    /// The README's logo: the app's icon with three balls juggled round its knot, one seamless loop.
    /// Two copies, on GitHub's light and dark page colours (a GIF's edges can't blend with the page).
    @MainActor func testLogo() throws {
        let loop = 8.0, fps = 24.0
        // Laps per loop, so every ball is back where it started when the loop begins again; the balls
        // overtake one another (different laps), as they do in the app (different paces).
        let laps = [2.0, 1.0, 3.0]
        for (name, page) in [("logo-light.gif", Color.white), ("logo-dark.gif", Color(hex: 0x0D1117))] {
            var frames: [CGImage] = []
            for i in 0..<Int(loop * fps) {
                let t = Double(i) / fps
                frames.append(try image(LogoFrame(time: t, pace: { laps[$0] * 2 * .pi / loop }, page: page), scale: 2))
            }
            try writeGIF(frames, delays: Array(repeating: 1 / fps, count: frames.count), name)
        }
    }

    /// The README's contributors: each a round photo in a ring of the knot's two colours, name and handle
    /// beneath, and one more circle for everyone else. Transparent, with the text in GitHub's own colours
    /// for its light and dark pages. (The photos are the GitHub ones, kept in docs/images/contributors.)
    @MainActor func testContributors() throws {
        let people = [("doneumark", "Don Neumark"), ("francisziv", "Ziv Francis")]
        for (theme, ink, quiet) in [("light", Color(hex: 0x1F2328), Color(hex: 0x59636E)),
                                    ("dark", Color(hex: 0xE6EDF3), Color(hex: 0x9198A1))] {
            for (login, name) in people {
                let photo = try XCTUnwrap(NSImage(contentsOf: Self.out.appendingPathComponent("contributors/\(login).jpg")))
                let view = Contributor(name: name, handle: "@\(login)", ink: ink, quiet: quiet) {
                    Image(nsImage: photo).resizable().scaledToFill()
                }
                try write(view, "contributors/\(login)-\(theme).png")
            }
            let more = Contributor(name: "More", handle: "all contributors", ink: ink, quiet: quiet) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Theme.violet.opacity(0.22), Theme.claude.opacity(0.22)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text("+2").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundColor(ink)
                }
            }
            try write(more, "contributors/more-\(theme).png")
        }
    }

    /// Every status symbol, with what it means.
    @MainActor func testStatuses() throws {
        struct Item { let name: String, status: SessionStatus, unseen: Bool, failed: Bool, openAI: Bool }
        let items = [
            Item(name: "Needs you", status: .waiting, unseen: false, failed: false, openAI: false),
            Item(name: "Working", status: .thinking, unseen: false, failed: false, openAI: false),
            Item(name: "ChatGPT or Codex working", status: .thinking, unseen: false, failed: false, openAI: true),
            Item(name: "Done, not seen yet", status: .done, unseen: true, failed: false, openAI: false),
            Item(name: "Done", status: .done, unseen: false, failed: false, openAI: false),
            Item(name: "Hit an error", status: .done, unseen: false, failed: true, openAI: false),
        ]
        let view = HStack(alignment: .top, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                VStack(spacing: 10) {
                    StatusDot(status: item.status, size: 44, unseen: item.unseen, failed: item.failed, openAI: item.openAI)
                        .frame(width: 44, height: 44)
                        .modifier(UnseenMark(shown: item.unseen)) // (as a row puts it on its icon)
                    Text(item.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.chipText)
                        .multilineTextAlignment(.center)
                        .frame(width: 104)
                }
                .frame(width: 118)
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x130F22)))
        .environment(\.colorScheme, .dark)
        try write(view, "statuses.png")
    }

    // MARK: - Pieces

    static var listHeight: CGFloat {
        Metrics.header + Metrics.search + CGFloat(groups.count) * Metrics.groupLabel
            + CGFloat(sessions.count) * Metrics.row + CGFloat(sessions.count - groups.count) * Metrics.rowSpacing + Metrics.bottom
    }

    @MainActor private func image(_ view: some View, scale: CGFloat = 2) throws -> CGImage {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = scale
        return try XCTUnwrap(renderer.cgImage)
    }

    @MainActor private func write(_ view: some View, _ name: String, scale: CGFloat = 2) throws {
        let rep = NSBitmapImageRep(cgImage: try image(view, scale: scale))
        try FileManager.default.createDirectory(at: Self.out, withIntermediateDirectories: true)
        // (A photo-like backdrop: JPEG keeps it a fraction of the size, at no visible cost at this scale.)
        let data = name.hasSuffix(".jpg") ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
            : rep.representation(using: .png, properties: [:])
        try XCTUnwrap(data).write(to: Self.out.appendingPathComponent(name))
    }

    private func writeGIF(_ frames: [CGImage], delays: [Double], _ name: String) throws {
        let url = Self.out.appendingPathComponent(name) as CFURL
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url, UTType.gif.identifier as CFString, frames.count, nil))
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (frame, delay) in zip(frames, delays) {
            CGImageDestinationAddImage(dest, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }
}

/// The open list (or the strip), as `SessionList` lays it out, from Juggle's own views.
private struct DemoList: View {
    let closed: Bool
    /// A fixed moment for the mark (a frame of an animation); nil: it moves on its own.
    var time: Double?

    var body: some View {
        let sessions = ReadmeShots.sessions
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Metrics.symbolGap) {
                Tile().overlay(Mark(working: sessions.filter { $0.status == .thinking }.count, time: time).frame(width: 30, height: 30))
                Text("Juggle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .besideIcons()
                Spacer(minLength: 0)
                let unseen = sessions.filter(\.marked).count
                Text("\(unseen) unseen")
                    .font(.system(size: 11, weight: .semibold))
                    .ink(.working)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(Theme.claude.opacity(0.16)))
                    .besideIcons()
                Grip().besideIcons()
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, Metrics.margin)
            .frame(height: Metrics.header, alignment: .top)
            // `SearchBox` as it draws itself while empty (its text field is an AppKit view, which the
            // off-screen renderer can't draw).
            HStack(spacing: Metrics.symbolGap) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .ink(.quiet)
                    .opacity(closed ? 0.75 : 1)
                    .frame(width: Metrics.symbol)
                Text("Search sessions").font(.system(size: 13)).ink(.quiet).besideIcons()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.inner)
            .frame(height: Metrics.searchField)
            .background(RoundedRectangle(cornerRadius: Metrics.plate, style: .continuous).fill(Theme.raised).opacity(closed ? 0 : 1))
                .padding(.horizontal, Metrics.gutter)
                .frame(height: Metrics.search, alignment: .top)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ReadmeShots.groups) { group in
                    GroupHeader(group: group, folded: false, bare: closed) {}
                    VStack(spacing: Metrics.rowSpacing) {
                        ForEach(group.sessions) { s in
                            SessionRow(session: s, compact: closed, action: {}, onPin: {}, onClose: {})
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.gutter)
        }
        .padding(.bottom, Metrics.bottom)
        .frame(width: Metrics.listWidth, alignment: .leading)
        .environment(\.stripClosed, closed)
    }
}

/// Juggle's glass over what is behind it: blurred, under the night veil and the sheen, with its rim and shadow.
private struct Glass<Backdrop: View>: View {
    let backdrop: Backdrop
    let frame: CGRect
    let width: CGFloat
    var radius: CGFloat = 22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(Color.black.opacity(0.34))
                .frame(width: width, height: frame.height)
                .blur(radius: 12)
                .offset(x: frame.minX, y: frame.minY + 6)
            backdrop
                .blur(radius: 26)
                .mask(alignment: .topLeading) { shape.frame(width: width, height: frame.height).offset(x: frame.minX, y: frame.minY) }
            ZStack {
                shape.fill(Theme.glassDim)
                shape.fill(Theme.glassSheen)
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom),
                                   lineWidth: 1)
            }
            .frame(width: width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
        }
    }
}

/// A notice beside the strip, as `Callout` draws it: the title, then what the session asks.
private struct Notice<Backdrop: View>: View {
    let session: Session
    let text: String
    let backdrop: Backdrop

    var body: some View {
        CalloutLines(session: session, text: text)
        .padding(.horizontal, Metrics.calloutPadding)
        .frame(height: Metrics.callout)
        .background(session.status == .waiting ? Capsule().fill(Callout.needsYou) : nil)
        .background(Capsule().fill(Theme.glassSheen))
        .background(Capsule().fill(Theme.glassDim))
        .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.10)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 3)
        .fixedSize()
    }
}

/// A desktop for the pictures: a dark wallpaper lit in Juggle's colours, and an editor window at work.
private struct Desktop: View {
    let size: CGSize
    var plain = false
    var editor = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x1A1430), Color(hex: 0x0C0A16)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Theme.violet.opacity(plain ? 0.35 : 0.55)).frame(width: size.width * 0.7).blur(radius: 120)
                .offset(x: size.width * 0.45, y: -size.height * 0.35)
            Circle().fill(Theme.claude.opacity(plain ? 0.25 : 0.45)).frame(width: size.width * 0.5).blur(radius: 120)
                .offset(x: -size.width * 0.1, y: size.height * 0.45)
            Circle().fill(Color(hex: 0x2BB3C0).opacity(plain ? 0.12 : 0.22)).frame(width: size.width * 0.4).blur(radius: 110)
                .offset(x: size.width * 0.75, y: size.height * 0.55)
            if editor, size.width > 900 { Editor().frame(width: 700, height: 500).offset(x: 96, y: 120) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}

/// An editor window with code in it, drawn as lines of colour (no real code to read).
private struct Editor: View {
    private static let lines: [[(CGFloat, UInt32)]] = [
        [(46, 0xC678DD), (90, 0xE5C07B), (30, 0xABB2BF)], [(24, 0xC678DD), (140, 0x61AFEF), (60, 0xABB2BF)],
        [(60, 0xABB2BF), (110, 0x98C379)], [(40, 0xC678DD), (70, 0xE06C75), (120, 0xABB2BF)], [],
        [(30, 0x5C6370), (220, 0x5C6370)], [(46, 0xC678DD), (120, 0x61AFEF), (24, 0xABB2BF)],
        [(70, 0xABB2BF), (90, 0xD19A66), (50, 0xABB2BF)], [(90, 0xE06C75), (60, 0x98C379)],
        [(40, 0xC678DD), (180, 0xABB2BF)], [], [(46, 0xC678DD), (100, 0xE5C07B)],
        [(60, 0xABB2BF), (130, 0x61AFEF), (40, 0xD19A66)], [(80, 0x98C379), (90, 0xABB2BF)],
        [(24, 0xC678DD), (60, 0xE06C75)], [], [(30, 0x5C6370), (160, 0x5C6370)],
        [(46, 0xC678DD), (150, 0x61AFEF)], [(70, 0xABB2BF), (60, 0xD19A66), (90, 0x98C379)],
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Color(hex: UInt32($0))).frame(width: 12, height: 12) }
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x21252B))
            VStack(alignment: .leading, spacing: 11) {
                ForEach(Self.lines.indices, id: \.self) { i in
                    HStack(spacing: 7) {
                        Text("\(i + 1)").font(.system(size: 10, design: .monospaced)).foregroundColor(Color(hex: 0x4B5263)).frame(width: 18)
                        ForEach(Self.lines[i].indices, id: \.self) { j in
                            Capsule().fill(Color(hex: Self.lines[i][j].1).opacity(0.75)).frame(width: Self.lines[i][j].0, height: 7)
                        }
                    }
                    .frame(height: 12)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(hex: 0x282C34))
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 30, x: 0, y: 18)
    }
}

/// The app's icon, drawn: a dark rounded square with Juggle's mark, here with three balls in the air.
private struct LogoFrame: View {
    let time: Double
    let pace: (Int) -> Double
    let page: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        ZStack {
            page
            shape.fill(LinearGradient(colors: [Color(hex: 0x2B2541), Color(hex: 0x17142A)], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 3)
            Canvas { context, size in
                JuggleMark.draw(in: &context, size: size, working: 3, time: time, pace: pace)
            }
            .frame(width: 96, height: 96)
        }
        .frame(width: 128, height: 128)
    }
}

/// The round button, as `WidgetButton` draws it: the mark juggling one ball per working session, a violet ball
/// resting at the bottom for each session that needs you (with the ring violet), and the count of sessions that
/// changed unseen on its rim.
private struct DemoButton: View {
    var time: Double?
    var body: some View {
        let sessions = ReadmeShots.sessions
        let mark: CGFloat = 42
        let motion = WidgetMotion()
        motion.update(sessions, now: 0, reduceMotion: false)
        let frame = motion.frame(at: 0, markTime: 0)
        return ZStack {
            Circle()
                .strokeBorder(LinearGradient(colors: [Theme.claude, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing),
                              lineWidth: JuggleMark.lineWidth(for: mark))
                .opacity(frame.gradientRing)
            Circle().strokeBorder(Theme.violet, lineWidth: JuggleMark.lineWidth(for: mark)).opacity(frame.violetRing)
            // The juggling balls in the colours the widget gives them (violet last), as `WidgetFace` draws them.
            Mark(working: frame.juggling.count, palette: frame.juggling, time: time).frame(width: mark, height: mark)
            Canvas { context, _ in
                for ball in frame.balls { WidgetFace.draw(ball, in: &context) }
            }
        }
        .frame(width: Metrics.circle, height: Metrics.circle)
        .overlay(alignment: .topTrailing) {
            CountBadge(count: sessions.filter(\.marked).count).offset(x: 6, y: -6)
        }
    }
}

/// One contributor: a round picture in a ring of the knot's colours, with a name and a quieter line beneath.
private struct Contributor<Picture: View>: View {
    let name: String
    let handle: String
    let ink: Color
    let quiet: Color
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        VStack(spacing: 10) {
            picture()
                .frame(width: 88, height: 88)
                .clipShape(Circle())
                .padding(4)
                .overlay(Circle().strokeBorder(LinearGradient(colors: [Theme.violet, Theme.claude],
                                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5))
                .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
            VStack(spacing: 2) {
                Text(name).font(.system(size: 14, weight: .semibold)).foregroundColor(ink)
                Text(handle).font(.system(size: 12)).foregroundColor(quiet)
            }
        }
        .padding(.vertical, 8)
        .frame(width: 150)
    }
}

/// Juggle's mark, at a fixed moment of the README's loops when one is given (every ball back where it started
/// when the loop begins again), else as the app draws it.
private struct Mark: View {
    let working: Int
    /// The balls' palette colours, when not simply the first `working` ones.
    var palette: [Int]?
    let time: Double?
    static let loop = 4.8
    static let laps = [1.0, 1.0, 2.0, 1.0, 2.0, 1.0, 1.0, 2.0]

    var body: some View {
        if let time {
            Canvas { context, size in
                let pace: (Int) -> Double = { Self.laps[$0] * 2 * .pi / Self.loop }
                if let palette {
                    JuggleMark.draw(in: &context, size: size, balls: palette, time: time, pace: pace)
                } else {
                    JuggleMark.draw(in: &context, size: size, working: working, time: time, pace: pace)
                }
            }
        } else {
            JuggleMark(working: working)
        }
    }
}

/// The two ways to keep Juggle, side by side as two screens: the side strip at the right edge and the round
/// widget in the corner. `open` is how far each list is open (0 closed, 1 open).
private struct Modes: View {
    let open: Double
    let time: Double
    static let panel = CGSize(width: 540, height: ReadmeShots.listHeight + 64 + Metrics.gap + Metrics.circle + 28)
    static let gap: CGFloat = 32
    /// The space right of each list (and of the button), the same in both screens so the two line up.
    static let margin: CGFloat = 24
    static var size: CGSize { CGSize(width: panel.width * 2 + gap, height: panel.height) }

    var body: some View {
        HStack(spacing: Self.gap) {
            screen("Side strip", "Hover the strip at the screen's edge") { strip }
            screen("Round widget", "Hover the button, wherever you put it") { widget }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(hex: 0x0B0912))
    }

    private func screen(_ title: String, _ note: String, @ViewBuilder _ content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return ZStack(alignment: .topLeading) {
            shape.fill(LinearGradient(colors: [Color(hex: 0x1D1830), Color(hex: 0x141120)], startPoint: .top, endPoint: .bottom))
            content()
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                Text(note).font(.system(size: 12)).foregroundColor(Theme.secondary)
            }
            .padding(.leading, 22)
            .padding(.top, 18)
        }
        .frame(width: Self.panel.width, height: Self.panel.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
    }

    /// The strip at the right edge, widening into the list.
    private var strip: some View {
        let eased = 1 - pow(1 - open, 3)
        let width = Metrics.strip + (Metrics.listWidth - Metrics.strip) * eased
        return ZStack(alignment: .topLeading) {
            Slab(width: width, height: ReadmeShots.listHeight)
            DemoList(closed: width < 150, time: time)
                .frame(width: width, alignment: .leading).clipped()
        }
        .offset(x: Self.panel.width - Self.margin - width, y: 64)
    }

    /// The round button in the corner, the list fading in above it and settling from the button's side.
    private var widget: some View {
        let d = Metrics.circle
        let button = CGPoint(x: Self.panel.width - Self.margin - d, y: Self.panel.height - Self.margin - d)
        let p = 1 - pow(1 - open, 3)
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Slab(width: Metrics.listWidth, height: ReadmeShots.listHeight)
                DemoList(closed: false, time: time)
            }
            .scaleEffect(0.96 + 0.04 * p, anchor: .bottomTrailing)
            .offset(y: 8 * (1 - p))
            .opacity(min(1, open / 0.35))
            .offset(x: button.x + d - Metrics.listWidth, y: 64)
            ZStack {
                Circle().fill(Theme.glassDim)
                Circle().fill(Theme.glassSheen)
                DemoButton(time: time)
            }
            .frame(width: d, height: d)
            .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
            .offset(x: button.x, y: button.y)
        }
    }
}

/// The list's glass over a calm ground: its night veil, sheen, rim and shadow (no backdrop to blur).
private struct Slab: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            shape.fill(Theme.glassDim)
            shape.fill(Theme.glassSheen)
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom),
                               lineWidth: 1)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 6)
    }
}

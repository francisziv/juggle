import AppKit

/// The count of sessions that need you, on the menu bar icon. The ball that rides the knot's lower right loop
/// becomes the badge (it has dropped to you, as on the round widget): the knot stays whole and moves 2 pt left,
/// and the count sits beside it at its lower right, 1.1 pt clear of the stroke. On Retina a filled capsule with
/// the number knocked out; on a 1× screen, where that would blur, the bare digits in the same place and the same
/// width, so the bar never shifts between screens. A template image: macOS colours it for every bar.
enum MenuBadge {
    static let height: CGFloat = 16
    /// The capsule: from x = 17, 11 pt tall, 0.5 pt above the image's bottom (y goes up).
    static let capsuleX: CGFloat = 17
    static let capsuleHeight: CGFloat = 11

    /// The number shown for `count` sessions: none at 0, at most "99".
    static func label(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 99 ? "99" : "\(count)"
    }

    /// The capsule's width: a circle for one digit, wider for two.
    static func capsuleWidth(_ label: String) -> CGFloat { label.count > 1 ? 15 : 11 }

    /// The capsule, in the image's points.
    static func capsule(_ label: String) -> NSRect {
        NSRect(x: capsuleX, y: 0.5, width: capsuleWidth(label), height: capsuleHeight)
    }

    /// The icon's width: 22 pt with no count (today's icon), 29 with one digit, 33 with two.
    static func width(_ count: Int) -> CGFloat {
        guard let label = label(count) else { return 22 }
        return ceil(capsule(label).maxX + 0.5)
    }

    /// What VoiceOver says for the icon.
    static func accessibilityLabel(_ count: Int) -> String {
        switch count {
        case ...0: return "Juggle"
        case 1: return "Juggle, 1 session needs you"
        default: return "Juggle, \(count) sessions need you"
        }
    }

    /// The menu bar icon for `count` sessions that need you (today's icon, with its ball, when none does).
    static func icon(count: Int) -> NSImage {
        guard let label = label(count) else { return MenuBarItem.icon() }
        let badge = capsule(label)
        let image = NSImage(size: NSSize(width: width(count), height: height), flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            knot(centre: NSPoint(x: 9 - 0.83, y: height / 2 - 1.22)).stroke()
            if cg.userSpaceToDeviceSpaceTransform.a > 1.5 {
                retina(label, in: badge, cg)
            } else {
                single(label, in: badge)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityLabel(count)
        return image
    }

    /// Retina: the capsule, with the number (9 pt heavy, rounded) knocked out of it, optically centred.
    private static func retina(_ label: String, in badge: NSRect, _ cg: CGContext) {
        let h = badge.height
        NSColor.black.setFill()
        NSBezierPath(roundedRect: badge, xRadius: h / 2, yRadius: h / 2).fill()
        var font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .heavy)
        if let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: 9) ?? font }
        let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: NSColor.black])
        let s = text.size()
        cg.setBlendMode(.clear)
        text.draw(at: NSPoint(x: badge.midX - s.width / 2, y: badge.midY - s.height / 2 + 0.3))
        cg.setBlendMode(.normal)
    }

    /// 1×: no capsule, the bare digits (10 pt bold), on whole pixels.
    private static func single(_ label: String, in badge: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: NSColor.black])
        let s = text.size()
        text.draw(at: NSPoint(x: round(badge.midX - s.width / 2), y: round(badge.midY - s.height / 2)))
    }

    /// The trefoil of the panel's mark (see `JuggleMark`), as large as the bar's height allows, around `centre`
    /// (y goes up), stroked in black.
    static func knot(centre: NSPoint) -> NSBezierPath {
        let k = 2.6
        func point(_ u: Double) -> NSPoint {
            NSPoint(x: centre.x + k * (sin(u) + 2 * sin(2 * u)), y: centre.y - k * (cos(u) - 2 * cos(2 * u)))
        }
        let loop = NSBezierPath()
        for i in 0...240 {
            let p = point(Double(i) / 240 * 2 * .pi)
            if i == 0 { loop.move(to: p) } else { loop.line(to: p) }
        }
        loop.close()
        loop.lineWidth = 1.5
        loop.lineJoinStyle = .round
        NSColor.black.setStroke()
        return loop
    }
}

import SwiftUI

/// What is drawn on the round widget's disc: the ring, the mark with its juggling balls, and the balls that rest
/// at the bottom (or are on their way there or back). One canvas for all of them, so a ball that leaves the knot is
/// never drawn twice or missed on the frame it leaves; the resting balls sit outside the mark's own frame.
struct WidgetFace: View {
    @ObservedObject var motion: WidgetMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 30 frames a second while anything moves: balls juggling, falling, tossed up or fading, or the ring
        // breathing. At rest nothing redraws. (A paused timeline keeps the moment it paused at: draw now instead.)
        let paused = !motion.busy && (motion.juggling.isEmpty || reduceMotion)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { timeline in
            let t = paused ? Date().timeIntervalSinceReferenceDate : timeline.date.timeIntervalSinceReferenceDate
            let markTime = WidgetMotion.markTime(t, reduceMotion: reduceMotion)
            Self.face(motion.frame(at: t, markTime: markTime), markTime: markTime, tails: !reduceMotion)
        }
    }

    /// The disc's content for one frame (also how the README's pictures draw it).
    static func face(_ frame: WidgetFrame, markTime: Double, tails: Bool = true) -> some View {
        let ring = RestingSlots.ring
        return ZStack {
            // The ring carries the mark's two colours the other way round (orange on the left, where the path is
            // violet), so the two answer each other. It turns violet when a ball lands, and back once nothing waits.
            Circle()
                .strokeBorder(LinearGradient(colors: [Theme.claude, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing),
                              lineWidth: ring)
                .opacity(frame.gradientRing)
            Circle().strokeBorder(Theme.violet, lineWidth: ring).opacity(frame.violetRing)
            Canvas { context, _ in draw(frame, in: &context, markTime: markTime, tails: tails) }
        }
        .frame(width: RestingSlots.disc, height: RestingSlots.disc)
    }

    /// The mark and every ball, in the disc's points.
    /// `tails`: the juggling balls' motion tails (none with Reduce Motion, where they stand still).
    static func draw(_ frame: WidgetFrame, in context: inout GraphicsContext, markTime: Double, tails: Bool = true) {
        let inset = (RestingSlots.disc - RestingSlots.mark) / 2
        var mark = context
        mark.translateBy(x: inset, y: inset)
        JuggleMark.draw(in: &mark, size: CGSize(width: RestingSlots.mark, height: RestingSlots.mark),
                        balls: frame.juggling, time: markTime, tails: tails) { JuggleMark.pace($0) }
        for ball in frame.balls { draw(ball, in: &context) }
    }

    /// A ball off the knot: its tail, the glow on the ring under it, then the ball, its own colour under the violet.
    static func draw(_ ball: BallLook, in context: inout GraphicsContext) {
        let own = JuggleMark.colours(of: ball.palette)
        func disc(_ p: CGPoint, _ r: CGFloat, light: UInt32, base: UInt32, opacity: Double) {
            guard opacity > 0, r > 0 else { return }
            var layer = context
            layer.opacity = opacity
            layer.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .radialGradient(
                Gradient(colors: [Color(hex: light), Color(hex: base)]),
                center: CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.35), startRadius: 0, endRadius: r * 1.5))
        }
        for (step, blob) in ball.trail.enumerated().reversed() {
            let k = Double(step + 1)
            disc(blob.centre, blob.r * (1 - CGFloat(k) * 0.13), light: own.light, base: own.base,
                 opacity: (0.16 - k * 0.03) * ball.opacity)
        }
        if ball.glow > 0 {
            // A soft violet glow on the ring under the ball, its long side along the ring: it rests on the ring.
            let at = RestingSlots.point(angle: ball.angle, radius: RestingSlots.disc / 2 - RestingSlots.ring + 0.3)
            var glow = context
            glow.opacity = 0.40 * ball.glow * ball.opacity
            glow.addFilter(.blur(radius: 2))
            glow.translateBy(x: at.x, y: at.y)
            glow.rotate(by: .degrees(ball.angle - 90))
            glow.fill(Path(ellipseIn: CGRect(x: -4, y: -1.5, width: 8, height: 3)), with: .color(Theme.violet))
        }
        // (The violet comes over its own colour, so halfway it is a lit mix, never a muddy see-through grey.)
        if ball.violet < 1 { disc(ball.centre, ball.r, light: own.light, base: own.base, opacity: ball.opacity) }
        if ball.violet > 0 {
            disc(ball.centre, ball.r, light: RestingSlots.violetLight, base: RestingSlots.violetBase,
                 opacity: ball.violet * ball.opacity)
        }
    }
}

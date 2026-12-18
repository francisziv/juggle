import CoreGraphics
import Foundation

/// Where the round widget's resting balls sit: on a bowl at the bottom of the disc, each 0.5 pt off the ring.
/// (The disc's own points: 56 wide, y going down, the 42 pt mark centred in it.)
enum RestingSlots {
    static let disc: CGFloat = Metrics.circle
    static let mark: CGFloat = 42
    /// The ring is as thick as the mark's path.
    static var ring: CGFloat { JuggleMark.lineWidth(for: mark) }
    /// A resting ball's size, whatever it was while it juggled.
    static let ball: CGFloat = 6.5
    /// The slots' arc: 28 − 2.1 ring − 0.5 clear − 3.25 = 22.15 pt from the disc's centre.
    static var radius: CGFloat { disc / 2 - ring - 0.5 - ball / 2 }
    /// The most balls that rest; more waiting sessions add none (the ring, the badge and VoiceOver count them).
    static let most = 3
    /// A resting ball's needs-you violet, lighter than the ring so it stands off it.
    static let violetLight: UInt32 = 0xEEE9FF
    static let violetBase: UInt32 = 0x9478FF

    /// The angle of slot `i` of `n` (90°: straight down; y goes down): a bowl, ±15° for two, ±30° for three,
    /// so three never read as a "•••" typing row. The first slot is the left one.
    static func angle(_ i: Int, of n: Int) -> Double {
        let bowl: [Double] = n <= 1 ? [90] : n == 2 ? [105, 75] : [120, 90, 60]
        return bowl[min(max(i, 0), bowl.count - 1)]
    }

    /// A point at `angle` (degrees) and `radius` from the disc's centre.
    static func point(angle: Double, radius: CGFloat = radius) -> CGPoint {
        let a = angle * .pi / 180
        return CGPoint(x: disc / 2 + radius * CGFloat(cos(a)), y: disc / 2 + radius * CGFloat(sin(a)))
    }

    static func slot(_ i: Int, of n: Int) -> CGPoint { point(angle: angle(i, of: n)) }

    /// Where ball colour `palette` is on the knot at `markTime`, in the disc's points.
    static func onKnot(_ palette: Int, markTime: Double) -> CGPoint {
        let size = CGSize(width: mark, height: mark)
        let p = JuggleMark.point(JuggleMark.position(of: palette, at: markTime, pace: JuggleMark.pace(palette)), in: size)
        let inset = (disc - mark) / 2
        return CGPoint(x: p.x + inset, y: p.y + inset)
    }

    /// Its radius there, with `count` balls juggling.
    static func knotRadius(_ palette: Int, count: Int, markTime: Double) -> CGFloat {
        let u = JuggleMark.position(of: palette, at: markTime, pace: JuggleMark.pace(palette))
        return JuggleMark.radius(of: palette, count: count, at: u, width: mark)
    }
}

/// How long each change takes, in seconds of wall time.
enum BallTiming {
    static let fall = 0.55
    static let bounce = 0.3
    static let bounceHeight: CGFloat = 2.5
    /// The crossfade to violet as it lands, and back to its own colour as it is tossed up.
    static let tint = 0.3
    static let toss = 0.5
    /// Fading and shrinking to 60 % when it is done or removed.
    static let leave = 0.3
    /// Reduce Motion's fade in and out, and a ball that comes back within `repeatWindow`.
    static let fade = 0.2
    /// The others sliding over (spring 0.35 / 0.85): settled well within this.
    static let slide = 0.6
    /// The ring: two breaths of 1.2 s (opacity 1 → 0.45 → 1); it turns violet in a blink as the ball lands, and
    /// fades back to the gradient over 0.3 s once nothing waits.
    static let breath = 1.2
    static let breaths = 2.0
    static let ringIn = 0.1
    static let ringFade = 0.3
    /// A session that needs you again this soon after being tossed up fades in instead of falling.
    static let repeatWindow = 20.0
    /// The falling ball's tail: as the juggling balls' (4 steps back, 0.07 of the knot's time apart).
    static let tailStep = 0.07 / 0.85
}

enum Ease {
    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }

    /// A CSS-style cubic Bézier timing curve: the curve's y where its x is `t`.
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ t: Double) -> Double {
        let t = clamp(t)
        func coordinate(_ a: Double, _ b: Double, _ s: Double) -> Double {
            3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s
        }
        // x(s) rises from 0 to 1: halve the interval until it is close enough.
        var low = 0.0, high = 1.0, s = t
        for _ in 0..<40 {
            s = (low + high) / 2
            if coordinate(x1, x2, s) < t { low = s } else { high = s }
        }
        return coordinate(y1, y2, s)
    }

    /// Gravity: slow from rest, fast at the bottom.
    static func fall(_ t: Double) -> Double { bezier(0.55, 0, 1, 0.45, t) }

    static func out(_ t: Double) -> Double { let t = clamp(t); return 1 - (1 - t) * (1 - t) }

    /// A spring from 0 to 1 (SwiftUI's response and damping fraction) `t` seconds after it starts.
    static func spring(_ t: Double, response: Double = 0.35, damping: Double = 0.85) -> Double {
        guard t > 0 else { return 0 }
        let w0 = 2 * .pi / response
        let wd = w0 * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w0 * t) * (cos(wd * t) + damping * w0 / wd * sin(wd * t))
    }
}

/// What the widget needs to know of a session.
struct BallSession: Equatable {
    let id: String
    let status: SessionStatus
    /// When it came to its status (seconds, as `Date.timeIntervalSinceReferenceDate`).
    let since: Double
}

/// A ball as it is drawn at one moment (outside the knot: falling, resting, tossed up or leaving).
struct BallLook: Equatable {
    struct Blob: Equatable {
        var centre: CGPoint
        var r: CGFloat
    }

    var palette: Int
    var centre: CGPoint
    var r: CGFloat
    /// 0: its own colour; 1: the needs-you violet.
    var violet: Double
    var opacity: Double = 1
    /// The violet glow on the ring under it, 0 to 1.
    var glow: Double = 0
    /// Its angle round the disc's centre (for the glow).
    var angle: Double = 90
    /// Where it was a moment ago, newest first (the juggling balls' short tail).
    var trail: [Blob] = []
}

/// One moment of the round widget.
struct WidgetFrame: Equatable {
    /// The palette colours of the balls juggling on the knot.
    var juggling: [Int]
    var balls: [BallLook]
    /// The violet ring's opacity, and the quiet gradient ring's.
    var violetRing: Double
    var gradientRing: Double
}

/// The ring's state: violet from when the first ball landed, breathing (twice) only when the waiting count went
/// from 0 to 1 or more, back to the gradient once nothing waits.
struct RingState: Equatable {
    var violetFrom: Double?
    var breathFrom: Double?
    var clearFrom: Double?

    /// The violet ring's opacity and the gradient ring's at `t`.
    func opacities(at t: Double) -> (violet: Double, gradient: Double) {
        guard let from = violetFrom, t >= from else { return (0, 0.42) }
        var shown = Ease.clamp((t - from) / BallTiming.ringIn)
        if let clear = clearFrom { shown *= 1 - Ease.clamp((t - clear) / BallTiming.ringFade) }
        var violet = shown
        if let breath = breathFrom, t >= breath, t < breath + BallTiming.breath * BallTiming.breaths {
            let phase = (t - breath) / BallTiming.breath
            violet *= 1 - 0.55 * (1 - cos(2 * .pi * phase)) / 2
        }
        return (violet, 0.42 * (1 - shown))
    }

    /// When it is still again (nil: it is now).
    func settles(after t: Double) -> Double? {
        var end = -Double.infinity
        if let from = violetFrom { end = max(end, from + BallTiming.ringIn) }
        if let breath = breathFrom { end = max(end, breath + BallTiming.breath * BallTiming.breaths) }
        if let clear = clearFrom { end = max(end, clear + BallTiming.ringFade) }
        return end > t ? end : nil
    }
}

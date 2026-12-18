import CoreGraphics
import Foundation

/// The round widget's balls over time: which sessions juggle (each keeping its colour), which rest at the bottom
/// because they need you (at most 3), how each one got there or is leaving, and the ring. It is told what the
/// sessions are now and when, and answers what to draw at any moment, so the motion can be tested without a
/// screen. All times are seconds as `Date.timeIntervalSinceReferenceDate`.
final class WidgetMotion: ObservableObject {
    /// A ball in a slot at the bottom (it may still be on its way there).
    struct Resting: Equatable {
        enum Arrival: Equatable {
            /// Already there (what was so when the widget appeared).
            case still
            /// Falls from where it was on the knot (or from the inner top rim), with this radius at the start.
            case fall(from: CGPoint, radius: CGFloat)
            /// Fades in at its slot, already violet: Reduce Motion, a quick repeat, or a slot that came free.
            case fadeIn
        }

        let id: String
        let palette: Int
        var arrival: Arrival
        var since: Double
        var fromAngle: Double
        var toAngle: Double
        var slideStart: Double
    }

    /// A ball leaving its slot: tossed back up to the knot, or fading away.
    struct Leaving: Equatable {
        enum Kind: Equatable { case toss, fade(shrink: Bool) }
        let id: String
        let kind: Kind
        let start: Double
        let duration: Double
        let from: BallLook
        var end: Double { start + duration }
    }

    /// Something is moving: the widget's timeline runs. (Published, so a widget at rest pauses and one that
    /// starts moving wakes.)
    @Published private(set) var busy = false
    private(set) var resting: [Resting] = []
    private(set) var leaving: [Leaving] = []
    private(set) var ring = RingState()
    /// The working sessions, in the store's order.
    private(set) var juggling: [String] = []
    /// Each active session's ball colour, kept while it is active.
    private(set) var palette: [String: Int] = [:]
    private var known: [String: SessionStatus] = [:]
    private var waitingCount = 0
    private var tossedAt: [String: Double] = [:]
    private var started = false
    private var reduceMotion = false
    private var wake: DispatchWorkItem?

    /// The knot's time for a wall-clock time: the balls' own pace, or, with Reduce Motion, one still moment at which
    /// the balls stand apart.
    static func markTime(_ t: Double, reduceMotion: Bool) -> Double { reduceMotion ? 2 : t * 0.85 }

    /// The widget went off screen: when it is back it shows how things stand then, without replaying anything.
    func reset() {
        started = false
        resting = []
        leaving = []
        wake?.cancel()
        busy = false
    }

    func update(_ sessions: [Session], now: Double = Date().timeIntervalSinceReferenceDate, reduceMotion: Bool) {
        update(sessions.map { BallSession(id: $0.id, status: $0.status, since: $0.since.timeIntervalSinceReferenceDate) },
               now: now, reduceMotion: reduceMotion)
    }

    func update(_ sessions: [BallSession], now t: Double, reduceMotion: Bool) {
        let before = (resting, leaving, ring, juggling)
        let first = !started
        started = true
        self.reduceMotion = reduceMotion
        tidy(at: t)

        let waiting = sessions.filter { $0.status == .waiting }
            .sorted { ($0.since, $0.id) < ($1.since, $1.id) }
        let waitingIDs = Set(waiting.map(\.id))
        let status = Dictionary(sessions.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
        let wasJuggling = juggling
        juggling = sessions.filter { $0.status == .thinking }.map(\.id)
        assignColours(working: juggling, waiting: waiting.map(\.id))

        // Balls whose session no longer needs you leave their slot (the others close the gap).
        var kept: [Resting] = []
        for ball in resting {
            if waitingIDs.contains(ball.id) { kept.append(ball); continue }
            guard !first else { continue }
            let from = look(ball, at: t)
            if status[ball.id] == .thinking {
                tossedAt[ball.id] = t
                leaving.append(Leaving(id: ball.id, kind: reduceMotion ? .fade(shrink: false) : .toss, start: t,
                                       duration: reduceMotion ? BallTiming.fade : BallTiming.toss, from: from))
            } else {
                leaving.append(Leaving(id: ball.id, kind: .fade(shrink: !reduceMotion), start: t,
                                       duration: reduceMotion ? BallTiming.fade : BallTiming.leave, from: from))
            }
        }

        // Sessions that need you take the free slots, longest waiting first.
        var arrivals: [Resting.Arrival] = []
        var newcomers: Set<String> = []
        var repeats = 0
        for session in waiting where kept.count < RestingSlots.most && !kept.contains(where: { $0.id == session.id }) {
            let arrival: Resting.Arrival
            if first {
                arrival = .still
            } else if reduceMotion || known[session.id] == .waiting {
                arrival = .fadeIn
            } else if let tossed = tossedAt[session.id], t - tossed < BallTiming.repeatWindow {
                arrival = .fadeIn
                repeats += 1
            } else {
                let place = known[session.id] == .thinking ? wasJuggling.firstIndex(of: session.id) : nil
                arrival = fall(for: session.id, knotPlace: place, count: wasJuggling.count, at: t)
            }
            leaving.removeAll { $0.id == session.id }
            arrivals.append(arrival)
            newcomers.insert(session.id)
            let colour = palette[session.id] ?? 0
            kept.append(Resting(id: session.id, palette: colour, arrival: arrival, since: t,
                                fromAngle: 90, toAngle: 90, slideStart: t))
        }
        // Each ball slides to its place in the new bowl (a newcomer goes straight to its own).
        let n = kept.count
        for i in kept.indices {
            let target = RestingSlots.angle(i, of: n)
            if newcomers.contains(kept[i].id) {
                kept[i].fromAngle = target
                kept[i].toAngle = target
            } else if kept[i].toAngle != target {
                // (With Reduce Motion nothing moves: it takes its new place at once.)
                kept[i].fromAngle = reduceMotion ? target : angle(of: kept[i], at: t)
                kept[i].toAngle = target
                kept[i].slideStart = t
            }
        }
        resting = kept
        updateRing(waiting: waiting.count, arrivals: arrivals, repeats: repeats, first: first, at: t)
        known = status
        waitingCount = waiting.count
        schedule(at: t)
        if before != (resting, leaving, ring, juggling) { objectWillChange.send() }
    }

    // MARK: - What to draw

    /// The widget at `t`, with the knot at `markTime`.
    func frame(at t: Double, markTime: Double) -> WidgetFrame {
        let tossing = Set(leaving.filter { $0.kind == .toss && t < $0.end }.map(\.id))
        let onKnot = juggling.filter { !tossing.contains($0) }.compactMap { palette[$0] }
        var balls = resting.map { look($0, at: t) }
        for ball in leaving where t < ball.end {
            balls.append(look(ball, at: t, markTime: markTime, juggling: onKnot.count + 1))
        }
        let ringNow = ring.opacities(at: t)
        return WidgetFrame(juggling: Array(onKnot.prefix(JuggleMark.colours)), balls: balls,
                           violetRing: ringNow.violet, gradientRing: ringNow.gradient)
    }

    /// The angle a resting ball has reached on its slide.
    func angle(of ball: Resting, at t: Double) -> Double {
        ball.fromAngle + (ball.toAngle - ball.fromAngle) * Ease.spring(t - ball.slideStart)
    }

    private func look(_ ball: Resting, at t: Double) -> BallLook {
        let angle = angle(of: ball, at: t)
        let slot = RestingSlots.point(angle: angle)
        let r = RestingSlots.ball / 2
        var look = BallLook(palette: ball.palette, centre: slot, r: r, violet: 1, glow: 1, angle: angle)
        switch ball.arrival {
        case .still:
            break
        case .fadeIn:
            let shown = Ease.clamp((t - ball.since) / BallTiming.fade)
            look.opacity = shown
            look.glow = shown
        case let .fall(from, r0):
            let elapsed = t - ball.since
            // Where it is `s` of the way down (held at its slot once there).
            func at(_ s: Double) -> BallLook.Blob {
                let s = Ease.clamp(s)
                return BallLook.Blob(centre: CGPoint(x: from.x + (slot.x - from.x) * CGFloat(s),
                                                     y: from.y + (slot.y - from.y) * CGFloat(Ease.fall(s))),
                                     r: r0 + (r - r0) * CGFloat(s))
            }
            // The tail, as the juggling balls': it follows the ball down and, once it has landed, runs into its slot
            // under it rather than vanishing in the frame it lands.
            if elapsed < BallTiming.fall + BallTiming.tailDrain {
                look.trail = (1...4).map { at((elapsed - Double($0) * BallTiming.tailStep) / BallTiming.fall) }
            }
            if elapsed < BallTiming.fall {
                let now = at(elapsed / BallTiming.fall)
                look.centre = now.centre
                look.r = now.r
                look.violet = 0
                look.glow = 0
            } else {
                // One soft bounce, then still; violet comes over its own colour from the landing.
                let landed = elapsed - BallTiming.fall
                let u = landed / BallTiming.bounce
                if u < 1 { look.centre.y -= BallTiming.bounceHeight * CGFloat(sin(.pi * Ease.out(u))) }
                look.violet = Ease.clamp(landed / BallTiming.tint)
                look.glow = look.violet
            }
        }
        return look
    }

    private func look(_ ball: Leaving, at t: Double, markTime: Double, juggling: Int) -> BallLook {
        let u = Ease.clamp((t - ball.start) / ball.duration)
        var look = ball.from
        look.trail = []
        switch ball.kind {
        case .fade(let shrink):
            look.opacity = ball.from.opacity * (1 - u)
            look.glow = ball.from.glow * (1 - u)
            if shrink { look.r = ball.from.r * CGFloat(1 - 0.4 * u) }
        case .toss:
            // Back up to its place on the knot (which moves on meanwhile), easing out, its own colour returning.
            let colour = palette[ball.id] ?? ball.from.palette
            func at(_ s: Double, _ time: Double) -> BallLook.Blob {
                let s = Ease.clamp(s)
                let target = RestingSlots.onKnot(colour, markTime: time)
                let r = RestingSlots.knotRadius(colour, count: juggling, markTime: time)
                return BallLook.Blob(centre: CGPoint(x: ball.from.centre.x + (target.x - ball.from.centre.x) * CGFloat(s),
                                                     y: ball.from.centre.y + (target.y - ball.from.centre.y) * CGFloat(Ease.out(s))),
                                     r: ball.from.r + (r - ball.from.r) * CGFloat(s))
            }
            let now = at(u, markTime)
            look.palette = colour
            look.centre = now.centre
            look.r = now.r
            look.violet = ball.from.violet * (1 - Ease.clamp((t - ball.start) / BallTiming.tint))
            look.glow = ball.from.glow * (1 - u)
            look.trail = (1...4).map {
                at((t - Double($0) * BallTiming.tailStep - ball.start) / ball.duration, markTime - Double($0) * 0.07)
            }
        }
        return look
    }

    // MARK: - Keeping track

    /// Where a ball starts its fall: where it was on the knot, or the inner top rim if it wasn't juggling.
    private func fall(for id: String, knotPlace: Int?, count: Int, at t: Double) -> Resting.Arrival {
        let colour = palette[id] ?? 0
        // (Only the first 8 working sessions have a ball on the knot.)
        if let place = knotPlace, place < JuggleMark.colours {
            let time = Self.markTime(t, reduceMotion: false)
            return .fall(from: RestingSlots.onKnot(colour, markTime: time),
                         radius: RestingSlots.knotRadius(colour, count: min(max(count, 1), JuggleMark.colours), markTime: time))
        }
        return .fall(from: RestingSlots.point(angle: 270), radius: RestingSlots.ball / 2)
    }

    /// The order new sessions take the colours in: violet last, so a juggling ball is violet only when eight juggle
    /// (violet means "needs you" on the widget: a resting ball is violet). The logo's own order is unchanged.
    static let colourOrder = [0, 1, 3, 4, 5, 6, 7, 2]

    /// Each active session keeps its colour; a new one gets the first colour (in `colourOrder`) no other active
    /// session has. Colours stay distinct among the balls on the knot (up to 8): a resting ball is violet, so a
    /// working session may take its colour, and if the two ever juggle together the later one gets another.
    private func assignColours(working: [String], waiting: [String]) {
        let ids = Set(working + waiting)
        palette = palette.filter { ids.contains($0.key) }
        var taken = Set<Int>()
        for id in working {
            if let colour = palette[id], !taken.contains(colour) { taken.insert(colour) } else { palette[id] = nil }
        }
        let resting = Set(waiting.compactMap { palette[$0] })
        let all = Self.colourOrder
        for id in working where palette[id] == nil {
            let colour = all.first { !taken.contains($0) && !resting.contains($0) }
                ?? all.first { !taken.contains($0) } ?? taken.count % JuggleMark.colours
            palette[id] = colour
            taken.insert(colour)
        }
        for id in waiting where palette[id] == nil {
            let used = Set(palette.values)
            palette[id] = all.first { !used.contains($0) } ?? all.first { !taken.contains($0) } ?? 0
        }
    }

    private func updateRing(waiting: Int, arrivals: [Resting.Arrival], repeats: Int, first: Bool, at t: Double) {
        if first {
            ring = waiting > 0 ? RingState(violetFrom: -.infinity) : RingState()
            return
        }
        if waiting > 0 && waitingCount == 0 {
            // It turns violet when the first ball lands (at once if it fades in), and breathes only when this is
            // news: not with Reduce Motion, and not for a session that asked again moments after it was answered.
            let landing = arrivals.map { arrival -> Double in
                if case .fall = arrival { return t + BallTiming.fall }
                return t
            }.min() ?? t
            let news = !reduceMotion && repeats < arrivals.count
            ring = RingState(violetFrom: landing, breathFrom: news ? landing : nil)
        } else if waiting == 0 && waitingCount > 0 {
            if let from = ring.violetFrom, from <= t { ring.clearFrom = t } else { ring = RingState() }
        }
    }

    /// Drops what has finished: balls that left, arrivals done, a ring back to the gradient.
    private func tidy(at t: Double) {
        leaving.removeAll { t >= $0.end }
        tossedAt = tossedAt.filter { t - $0.value < BallTiming.repeatWindow }
        if let clear = ring.clearFrom, t >= clear + BallTiming.ringFade { ring = RingState() }
    }

    /// When everything is still again, or nil if it is now.
    func settles(after t: Double) -> Double? {
        var end = ring.settles(after: t) ?? -Double.infinity
        for ball in resting {
            switch ball.arrival {
            case .still: break
            case .fadeIn: end = max(end, ball.since + BallTiming.fade)
            case .fall:
                end = max(end, ball.since + BallTiming.fall + max(BallTiming.bounce, BallTiming.tint, BallTiming.tailDrain))
            }
            if ball.fromAngle != ball.toAngle { end = max(end, ball.slideStart + BallTiming.slide) }
        }
        for ball in leaving { end = max(end, ball.end) }
        return end > t ? end : nil
    }

    /// Keeps the timeline running until everything is still, then lets it pause.
    private func schedule(at t: Double) {
        wake?.cancel()
        guard let end = settles(after: t) else {
            if busy { busy = false }
            return
        }
        if !busy { busy = true }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let now = Date().timeIntervalSinceReferenceDate
            self.tidy(at: now)
            self.schedule(at: now)
            self.objectWillChange.send()
        }
        wake = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (end - t) + 0.05, execute: work)
    }
}

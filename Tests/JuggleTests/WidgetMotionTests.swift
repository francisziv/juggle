import XCTest
@testable import Juggle

/// The round widget's balls: which rest, where, how they get there, and when the ring breathes. Made-up sessions.
final class WidgetMotionTests: XCTestCase {
    private func s(_ id: String, _ status: SessionStatus, since: Double = 0) -> BallSession {
        BallSession(id: id, status: status, since: since)
    }

    /// A widget that has been on screen with these sessions since t = 0.
    private func widget(_ sessions: [BallSession], reduceMotion: Bool = false) -> WidgetMotion {
        let motion = WidgetMotion()
        motion.update(sessions, now: 0, reduceMotion: reduceMotion)
        return motion
    }

    // MARK: - Slots

    func testSlotAnglesMakeABowl() {
        XCTAssertEqual(RestingSlots.angle(0, of: 1), 90)
        XCTAssertEqual([0, 1].map { RestingSlots.angle($0, of: 2) }, [105, 75])
        XCTAssertEqual([0, 1, 2].map { RestingSlots.angle($0, of: 3) }, [120, 90, 60])
    }

    func testRestingBallsSitHalfAPointOffTheRing() {
        XCTAssertEqual(RestingSlots.ring, 2.1, accuracy: 0.001)
        XCTAssertEqual(RestingSlots.radius, 22.15, accuracy: 0.001)
        let bottom = RestingSlots.slot(0, of: 1)
        XCTAssertEqual(bottom.x, 28, accuracy: 0.001)
        // Its lowest point is 0.5 pt above the ring's inner edge (56 − 2.1).
        XCTAssertEqual(56 - 2.1 - (bottom.y + 3.25), 0.5, accuracy: 0.001)
        // With three, the outer two sit 2.9 pt higher than the middle one.
        XCTAssertEqual(RestingSlots.slot(1, of: 3).y - RestingSlots.slot(0, of: 3).y, 2.97, accuracy: 0.05)
    }

    // MARK: - Which balls rest

    func testAtMostThreeRestLongestWaitingFirst() {
        let motion = widget([s("d", .waiting, since: 4), s("a", .waiting, since: 1), s("c", .waiting, since: 3),
                             s("b", .waiting, since: 2), s("w", .thinking)])
        XCTAssertEqual(motion.resting.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(motion.juggling, ["w"])
    }

    func testAFreedSlotGoesToTheNextWaitingSessionByFadingIn() {
        let motion = widget([s("a", .waiting, since: 1), s("b", .waiting, since: 2), s("c", .waiting, since: 3),
                             s("d", .waiting, since: 4)])
        motion.update([s("b", .waiting, since: 2), s("c", .waiting, since: 3), s("d", .waiting, since: 4)], now: 30, reduceMotion: false)
        XCTAssertEqual(motion.resting.map(\.id), ["b", "c", "d"])
        XCTAssertEqual(motion.resting.last?.arrival, .fadeIn)
        // The ball that left fades and shrinks where it was.
        XCTAssertEqual(motion.leaving.map(\.id), ["a"])
        XCTAssertEqual(motion.leaving.first?.kind, .fade(shrink: true))
    }

    func testTheOthersSlideOverWhenOneLeaves() {
        let motion = widget([s("a", .waiting, since: 1), s("b", .waiting, since: 2), s("c", .waiting, since: 3)])
        motion.update([s("a", .waiting, since: 1), s("c", .waiting, since: 3)], now: 10, reduceMotion: false)
        guard let c = motion.resting.last else { return XCTFail("nothing resting") }
        XCTAssertEqual(c.fromAngle, 60)
        XCTAssertEqual(c.toAngle, 75)
        XCTAssertEqual(motion.angle(of: c, at: 10), 60, accuracy: 0.001)
        XCTAssertEqual(motion.angle(of: c, at: 11), 75, accuracy: 0.01)
    }

    func testWithReduceMotionTheOthersTakeTheirNewPlacesAtOnce() {
        let motion = widget([s("a", .waiting, since: 1)], reduceMotion: true)
        motion.update([s("a", .waiting, since: 1), s("b", .waiting, since: 2)], now: 10, reduceMotion: true)
        guard let a = motion.resting.first else { return XCTFail("nothing resting") }
        XCTAssertEqual(a.toAngle, 105)
        XCTAssertEqual(motion.angle(of: a, at: 10), 105, accuracy: 0.001)
        XCTAssertEqual(motion.frame(at: 10, markTime: 0).balls[0].centre, RestingSlots.slot(0, of: 2))
        // And one leaving: the other is at its new place in the same moment.
        motion.update([s("b", .waiting, since: 2)], now: 20, reduceMotion: true)
        guard let b = motion.resting.first else { return XCTFail("nothing resting") }
        XCTAssertEqual(motion.angle(of: b, at: 20), 90, accuracy: 0.001)
    }

    func testEachSessionKeepsItsColour() {
        let motion = widget([s("a", .thinking), s("b", .thinking), s("c", .thinking)])
        XCTAssertEqual(motion.palette, ["a": 0, "b": 1, "c": 3])
        // b stops: a and c keep theirs, and the next new one takes the first colour free.
        motion.update([s("a", .thinking), s("c", .thinking), s("d", .thinking)], now: 5, reduceMotion: false)
        XCTAssertEqual(motion.palette, ["a": 0, "c": 3, "d": 1])
        XCTAssertEqual(motion.frame(at: 5, markTime: 0).juggling, [0, 3, 1])
    }

    /// Violet means "needs you" on the widget: a juggling ball takes it only when eight juggle.
    func testNoJugglingBallIsVioletUnlessEightJuggle() {
        let violet = 2
        for working in 0...7 {
            for waiting in 0...5 {
                let motion = widget((0..<working).map { s("w\($0)", .thinking) } + (0..<waiting).map { s("n\($0)", .waiting, since: Double($0)) })
                XCTAssertFalse(motion.frame(at: 1, markTime: 0).juggling.contains(violet), "\(working) working, \(waiting) waiting")
            }
        }
        let eight = widget((0..<8).map { s("w\($0)", .thinking) })
        XCTAssertTrue(eight.frame(at: 1, markTime: 0).juggling.contains(violet))
    }

    func testEightBallsOnTheKnotNeverShareAColour() {
        let eight = (0..<8).map { s("w\($0)", .thinking) }
        let motion = widget(eight)
        motion.update(Array(eight.prefix(7)) + [s("w7", .waiting, since: 1)], now: 1, reduceMotion: false)
        motion.update(Array(eight.prefix(7)) + [s("w7", .waiting, since: 1), s("w8", .thinking)], now: 2, reduceMotion: false)
        let juggling = motion.frame(at: 3, markTime: 0).juggling
        XCTAssertEqual(juggling.count, 8)
        XCTAssertEqual(Set(juggling).count, 8)
        // The resting one goes back up: the eight on the knot still differ.
        motion.update(Array(eight.prefix(7)) + [s("w8", .thinking), s("w7", .thinking, since: 30)], now: 30, reduceMotion: false)
        XCTAssertEqual(Set(motion.frame(at: 31, markTime: 0).juggling).count, 8)
    }

    func testAtMostEightJuggle() {
        let motion = widget((0..<11).map { s("w\($0)", .thinking) })
        XCTAssertEqual(motion.frame(at: 1, markTime: 0).juggling.count, 8)
    }

    // MARK: - Arriving

    func testAWorkingSessionThatNeedsYouFallsFromTheKnot() {
        let motion = widget([s("a", .thinking), s("b", .thinking)])
        motion.update([s("a", .thinking), s("b", .waiting, since: 10)], now: 10, reduceMotion: false)
        guard case let .fall(from, _)? = motion.resting.first?.arrival else { return XCTFail("no fall") }
        let knot = RestingSlots.onKnot(1, markTime: WidgetMotion.markTime(10, reduceMotion: false))
        XCTAssertEqual(from.x, knot.x, accuracy: 0.001)
        XCTAssertEqual(from.y, knot.y, accuracy: 0.001)
        // It keeps its own colour as it falls, has a tail, and is gone from the knot at once.
        let falling = motion.frame(at: 10.3, markTime: 0)
        XCTAssertEqual(falling.juggling, [0])
        XCTAssertEqual(falling.balls.first?.violet, 0)
        XCTAssertEqual(falling.balls.first?.palette, 1)
        XCTAssertEqual(falling.balls.first?.trail.count, 4)
        // Landed at 0.55 s: one 2.5 pt bounce, violet over 0.3 s, then still at its slot.
        let heights = stride(from: 10.55, through: 10.9, by: 0.01).map {
            RestingSlots.slot(0, of: 1).y - motion.frame(at: $0, markTime: 0).balls[0].centre.y
        }
        XCTAssertEqual(heights.max() ?? 0, 2.5, accuracy: 0.01)
        XCTAssertEqual(heights.last ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(motion.frame(at: 10.55 + 0.15, markTime: 0).balls[0].violet, 0.5, accuracy: 0.01)
        // Its tail doesn't vanish as it lands: it runs into the slot under it, and is gone once there.
        let landing = motion.frame(at: 10.7, markTime: 0).balls[0]
        XCTAssertEqual(landing.trail.count, 4)
        XCTAssertEqual(landing.trail[0].centre, RestingSlots.slot(0, of: 1))
        XCTAssertLessThan(landing.trail[3].centre.y, RestingSlots.slot(0, of: 1).y)
        XCTAssertTrue(motion.frame(at: 10.55 + BallTiming.tailDrain + 0.01, markTime: 0).balls[0].trail.isEmpty)
        XCTAssertGreaterThanOrEqual(motion.settles(after: 10.6) ?? 0, 10.55 + BallTiming.tailDrain)
        let still = motion.frame(at: 12, markTime: 0).balls[0]
        XCTAssertEqual(still.centre, RestingSlots.slot(0, of: 1))
        XCTAssertEqual(still.violet, 1)
        XCTAssertEqual(still.glow, 1)
        XCTAssertTrue(still.trail.isEmpty)
    }

    func testASessionThatNeverJuggledDropsFromTheTopRim() {
        let motion = widget([])
        motion.update([s("a", .waiting, since: 3)], now: 3, reduceMotion: false)
        guard case let .fall(from, radius)? = motion.resting.first?.arrival else { return XCTFail("no fall") }
        XCTAssertEqual(from, RestingSlots.point(angle: 270))
        XCTAssertEqual(radius, 3.25)
    }

    func testWhatWasSoWhenTheWidgetAppearedIsShownStill() {
        let motion = widget([s("a", .waiting), s("b", .thinking)])
        XCTAssertEqual(motion.resting.first?.arrival, .still)
        XCTAssertEqual(motion.frame(at: 0, markTime: 0).violetRing, 1)
        XCTAssertNil(motion.ring.breathFrom)
        XCTAssertNil(motion.settles(after: 0))
    }

    func testReduceMotionFadesInAtTheSlotAlreadyViolet() {
        let motion = widget([s("a", .thinking)], reduceMotion: true)
        motion.update([s("a", .waiting, since: 1)], now: 1, reduceMotion: true)
        XCTAssertEqual(motion.resting.first?.arrival, .fadeIn)
        let half = motion.frame(at: 1.1, markTime: 0).balls[0]
        XCTAssertEqual(half.opacity, 0.5, accuracy: 0.001)
        XCTAssertEqual(half.violet, 1)
        XCTAssertEqual(half.centre, RestingSlots.slot(0, of: 1))
        // The ring turns violet at once, and doesn't breathe.
        XCTAssertEqual(motion.ring.violetFrom, 1)
        XCTAssertNil(motion.ring.breathFrom)
        // Answered: it fades out in place, and the ball is back on the knot at once.
        motion.update([s("a", .thinking, since: 5)], now: 5, reduceMotion: true)
        XCTAssertEqual(motion.leaving.first?.kind, .fade(shrink: false))
        XCTAssertEqual(motion.frame(at: 5.05, markTime: 0).juggling, [0])
    }

    func testNeedingYouAgainSoonAfterFadesInWithoutBreaths() {
        let motion = widget([s("a", .waiting)])
        motion.update([s("a", .thinking, since: 2)], now: 2, reduceMotion: false)
        XCTAssertEqual(motion.leaving.first?.kind, .toss)
        // Tossed up: not on the knot until the toss ends.
        XCTAssertEqual(motion.frame(at: 2.2, markTime: 0).juggling, [])
        XCTAssertEqual(motion.frame(at: 2.6, markTime: 0).juggling, [0])
        motion.update([s("a", .waiting, since: 12)], now: 12, reduceMotion: false)
        XCTAssertEqual(motion.resting.first?.arrival, .fadeIn)
        XCTAssertNil(motion.ring.breathFrom)
        // Later than 20 s: it falls again, and the ring breathes.
        motion.update([s("a", .thinking, since: 20)], now: 20, reduceMotion: false)
        motion.update([s("a", .waiting, since: 41)], now: 41, reduceMotion: false)
        guard case .fall? = motion.resting.first?.arrival else { return XCTFail("no fall") }
        XCTAssertEqual(motion.ring.breathFrom, 41.55)
    }

    // MARK: - The ring

    func testTheRingTurnsVioletWhenTheBallLandsAndBreathesTwice() {
        let motion = widget([s("a", .thinking)])
        motion.update([s("a", .waiting, since: 1)], now: 1, reduceMotion: false)
        XCTAssertEqual(motion.ring.violetFrom, 1.55)
        XCTAssertEqual(motion.frame(at: 1.4, markTime: 0).violetRing, 0)
        XCTAssertEqual(motion.frame(at: 1.4, markTime: 0).gradientRing, 0.42)
        // It turns violet over the same 0.3 s as the ball.
        XCTAssertEqual(motion.ring.opacities(at: 1.55 + 0.15).gradient, 0.21, accuracy: 0.001)
        XCTAssertEqual(motion.ring.opacities(at: 1.55 + 0.3).gradient, 0, accuracy: 0.001)
        // Halfway through each breath it is at 0.45; after two, steady.
        XCTAssertEqual(motion.ring.opacities(at: 1.55 + 0.6).violet, 0.45, accuracy: 0.001)
        XCTAssertEqual(motion.ring.opacities(at: 1.55 + 1.8).violet, 0.45, accuracy: 0.001)
        XCTAssertEqual(motion.ring.opacities(at: 1.55 + 2.4).violet, 1, accuracy: 0.001)
        XCTAssertEqual(motion.ring.opacities(at: 10).violet, 1)
        XCTAssertEqual(motion.ring.opacities(at: 10).gradient, 0)
        XCTAssertEqual(motion.settles(after: 2), 1.55 + 2.4)
    }

    func testASecondSessionGetsOnlyItsFall() {
        let motion = widget([s("a", .waiting), s("b", .thinking)])
        motion.update([s("a", .waiting), s("b", .waiting, since: 3)], now: 3, reduceMotion: false)
        XCTAssertEqual(motion.ring, RingState(violetFrom: -.infinity))
        guard case .fall? = motion.resting.last?.arrival else { return XCTFail("no fall") }
    }

    func testTheGradientRingReturnsOnceNothingWaits() {
        let motion = widget([s("a", .waiting)])
        motion.update([s("a", .done, since: 4)], now: 4, reduceMotion: false)
        XCTAssertEqual(motion.ring.opacities(at: 4.15).violet, 0.5, accuracy: 0.001)
        XCTAssertEqual(motion.ring.opacities(at: 4.3).gradient, 0.42, accuracy: 0.001)
        // The ball fades and shrinks to 60 % over 0.3 s.
        let leaving = motion.frame(at: 4.3, markTime: 0)
        XCTAssertTrue(leaving.balls.isEmpty)
        XCTAssertEqual(motion.frame(at: 4.15, markTime: 0).balls[0].r, 3.25 * 0.8, accuracy: 0.001)
    }

    // MARK: - Timing curves

    func testGravityStartsSlowAndEndsFast() {
        XCTAssertEqual(Ease.fall(0), 0, accuracy: 0.0001)
        XCTAssertEqual(Ease.fall(1), 1, accuracy: 0.0001)
        // True gravity: the height fallen grows with the square of the time.
        XCTAssertEqual(Ease.fall(0.5), 0.25, accuracy: 0.0001)
        XCTAssertEqual(Ease.fall(0.8), 0.64, accuracy: 0.0001)
        XCTAssertEqual(Ease.fall(2), 1)
        XCTAssertEqual(Ease.spring(0), 0)
        XCTAssertEqual(Ease.spring(1), 1, accuracy: 0.001)
    }
}

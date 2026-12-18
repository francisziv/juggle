import XCTest
@testable import Juggle

/// The round's features over the same list: a Codex session waiting for an approval counts everywhere a Claude
/// Code one does (⌃⌥N, the menu bar count, the resting balls, the round button's words). Made-up sessions only.
final class TogetherTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ id: String, _ status: SessionStatus, since minutes: Double, _ live: LiveText? = nil) -> Session {
        var s = Session(id: id, title: id, cwd: "/tmp/\(id)", appBundle: "", termProgram: "", status: status,
                        since: t0.addingTimeInterval(minutes * 60), lastUpdate: t0)
        s.live = live
        return s
    }

    private var sessions: [Session] {
        [
            session("billing", .waiting, since: 2, .allow("Bash", "npm test")),
            session(ChatGPTWatcher.idPrefix + "csv", .waiting, since: 0, .allow("command", "cargo test")),
            session("api", .thinking, since: 1, .doing("Editing", "RateLimiter.swift", file: true)),
            session(ChatGPTWatcher.idPrefix + "dates", .thinking, since: 3, .doing("Running", "cargo bench")),
            session("lisbon", .done, since: 4),
        ]
    }

    func testNextNeedsYouGoesToTheCodexApprovalWaitingLongestThenRoundAgain() {
        let first = NeedsYouOrder.next(after: nil, in: sessions)
        XCTAssertEqual(first?.id, ChatGPTWatcher.idPrefix + "csv")
        let second = NeedsYouOrder.next(after: first.map(NeedsYouOrder.Mark.init), in: sessions)
        XCTAssertEqual(second?.id, "billing")
        XCTAssertEqual(NeedsYouOrder.next(after: second.map(NeedsYouOrder.Mark.init), in: sessions)?.id, first?.id)
    }

    func testTheMenuBarCountsBoth() {
        let waiting = sessions.filter { $0.status == .waiting }.count
        XCTAssertEqual(waiting, 2)
        XCTAssertEqual(MenuBadge.accessibilityLabel(waiting), "Juggle, 2 sessions need you")
        XCTAssertEqual(MenuBadge.icon(count: waiting).size.width, 29)
    }

    func testBothRestOnTheRoundButtonAndItSaysWhatTheyAsk() {
        let motion = WidgetMotion()
        motion.update(sessions, now: 0, reduceMotion: false)
        XCTAssertEqual(motion.resting.count, 2)
        XCTAssertEqual(motion.frame(at: 0, markTime: 2).juggling.count, 2)
        XCTAssertEqual(WidgetSpeech.summary(sessions: sessions, working: 2, unseen: 0),
                       "2 need you: Allow Bash: npm test; Allow command: cargo test, 2 working")
    }

    func testTheKeyboardStartsOnTheFirstRowThatNeedsYouWhateverItsSource() {
        let rows = [session("api", .thinking, since: 1), session(ChatGPTWatcher.idPrefix + "csv", .waiting, since: 0)]
        let groups = [SessionGroup(label: "CLI", sessions: [rows[0]]), SessionGroup(label: "Codex", sessions: [rows[1]])]
        XCTAssertEqual(KeyRules.start(KeyRules.rows(in: groups) { _ in false }), ChatGPTWatcher.idPrefix + "csv")
    }
}

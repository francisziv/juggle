import XCTest
@testable import Juggle

/// The live line's state rules (spec §1.5): which call a prompt is about, when the line calms down, how
/// long a phrase stays, and that it is never written to disk. Made-up sessions only.
final class LiveStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func input(_ json: String) -> ToolInput {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return (try? decoder.decode(ToolInput.self, from: Data(json.utf8))) ?? ToolInput()
    }

    func testAPromptIsAboutTheNewestCallThatHasNotFinished() {
        var t = ToolTracker()
        _ = t.started(id: "a", tool: "Read", input: input(#"{"file_path": "/x/a.swift"}"#), subagent: false, at: t0)
        _ = t.started(id: "b", tool: "Bash", input: input(#"{"command": "npm test"}"#), subagent: false, at: t0)
        let ask = t.askForPrompt(message: nil, at: t0.addingTimeInterval(6))
        XCTAssertEqual(ask.text, "Allow Bash: npm test?")
        XCTAssertEqual(t.asked, "b")
        // A parallel call that ends says nothing about the one that waits; that one's end does.
        XCTAssertFalse(t.endsAsk("a"))
        XCTAssertTrue(t.endsAsk("b"))
    }

    /// A subagent's prompt, answered (or denied) with no end heard for its call: the same subagent moving on, or
    /// the call that ran the subagent ending, means it was answered. Another subagent working does not.
    func testASubagentsAskEndsWhenThatSubagentMovesOn() {
        var t = ToolTracker()
        _ = t.started(id: "task", tool: "Task", input: input(#"{"description": "Clean up"}"#), subagent: false, at: t0)
        _ = t.started(id: "s1", tool: "Bash", input: input(#"{"command": "rm -rf build"}"#), subagent: true, agent: "agent-1", at: t0)
        _ = t.started(id: "o1", tool: "Read", input: nil, subagent: true, agent: "agent-2", at: t0)
        XCTAssertEqual(t.askForPrompt(message: "Claude needs your permission to use Bash", at: t0.addingTimeInterval(6)).text,
                       "Allow Bash: rm -rf build?")
        XCTAssertEqual(t.asked, "s1")
        // Another subagent's calls say nothing about it.
        XCTAssertFalse(t.endsAsk("o2", starting: true, agent: "agent-2"))
        XCTAssertFalse(t.endsAsk("o1"))
        // The subagent that asked starts its next call: it was answered.
        XCTAssertTrue(t.endsAsk("s2", starting: true, agent: "agent-1"))
        // The call that ran it ends: its subagents are done.
        XCTAssertTrue(t.endsAsk("task"))
    }

    func testTheMessageNamesTheTool() {
        var t = ToolTracker()
        _ = t.started(id: "a", tool: "Bash", input: input(#"{"command": "npm test"}"#), subagent: false, at: t0)
        _ = t.started(id: "b", tool: "Edit", input: input(#"{"file_path": "/x/b.swift"}"#), subagent: false, at: t0)
        let named = t.askForPrompt(message: "Claude needs your permission to use Bash", at: t0.addingTimeInterval(6))
        XCTAssertEqual(named.text, "Allow Bash: npm test?")
        // Nothing pending of the tool it names: the message's own words.
        var u = ToolTracker()
        XCTAssertEqual(u.askForPrompt(message: "Claude needs your permission to use WebFetch", at: t0).text, "Allow WebFetch?")
        // Nothing usable at all.
        var v = ToolTracker()
        XCTAssertEqual(v.askForPrompt(message: nil, at: t0).text, "Waiting for your approval")
    }

    func testOldCallsAreNotWhatAPromptIsAbout() {
        var t = ToolTracker()
        _ = t.started(id: "a", tool: "Bash", input: input(#"{"command": "npm test"}"#), subagent: false, at: t0)
        XCTAssertEqual(t.askForPrompt(message: nil, at: t0.addingTimeInterval(45)).text, "Waiting for your approval")
    }

    func testPermissionRequestGivesTheExactCall() {
        var t = ToolTracker()
        _ = t.started(id: "a", tool: "Bash", input: input(#"{"command": "npm test"}"#), subagent: false, at: t0)
        _ = t.started(id: "b", tool: "Bash", input: input(#"{"command": "npm run lint"}"#), subagent: false, at: t0)
        t.permissionRequested(tool: "Bash", input: input(#"{"command": "npm test"}"#), at: t0.addingTimeInterval(0.5))
        XCTAssertEqual(t.askForPrompt(message: nil, at: t0.addingTimeInterval(6)).text, "Allow Bash: npm test?")
        XCTAssertEqual(t.asked, "a")
    }

    func testAQuestionStaysTheAskWhenAPromptFollows() {
        var t = ToolTracker()
        _ = t.started(id: "q", tool: "AskUserQuestion", input: input(#"{"questions": [{"question": "Ship it?"}]}"#), subagent: false, at: t0)
        t.asking("q")
        XCTAssertEqual(t.askForPrompt(message: nil, at: t0.addingTimeInterval(6)).text, "Ship it?")
    }

    func testCalmComesOnlyWhenTheMainAgentHasNothingRunning() {
        var t = ToolTracker()
        _ = t.started(id: "a", tool: "Agent", input: input(#"{"description": "Look around"}"#), subagent: false, at: t0)
        _ = t.started(id: "s1", tool: "Read", input: nil, subagent: true, at: t0)
        XCTAssertFalse(t.finished(id: "s1")) // the agent still runs
        XCTAssertTrue(t.finished(id: "a"))
    }

    func testSeveralAlikeCallsAreCounted() {
        var t = ToolTracker()
        XCTAssertEqual(t.started(id: "1", tool: "Read", input: input(#"{"file_path": "/x/a"}"#), subagent: false, at: t0)?.text, "Reading a")
        XCTAssertEqual(t.started(id: "2", tool: "Read", input: input(#"{"file_path": "/x/b"}"#), subagent: false, at: t0)?.text, "Reading 2 files")
        XCTAssertNil(t.started(id: "3", tool: "Read", input: nil, subagent: true, at: t0)) // a subagent's says nothing
        XCTAssertNil(t.started(id: "4", tool: "TodoWrite", input: nil, subagent: false, at: t0)) // bookkeeping keeps the line
    }

    func testAPhraseStaysAtLeastItsDwell() {
        XCTAssertEqual(LiveBook.wait(shownAt: nil, now: t0), 0)
        XCTAssertEqual(LiveBook.wait(shownAt: t0, now: t0.addingTimeInterval(0.5)), 1.0, accuracy: 0.001)
        XCTAssertEqual(LiveBook.wait(shownAt: t0, now: t0.addingTimeInterval(3)), 0)
    }

    func testTheLineShowsOnlyInTheStateItBelongsTo() {
        var s = Session(id: "s", title: "Demo", cwd: "/tmp/demo", appBundle: "", termProgram: "", status: .waiting,
                        since: t0, lastUpdate: t0)
        s.live = .allow("Bash", "npm test")
        XCTAssertEqual(s.liveLine?.text, "Allow Bash: npm test?")
        s.status = .thinking
        XCTAssertNil(s.liveLine)
        s.live = .doing("Editing", "a.swift", file: true)
        XCTAssertEqual(s.liveLine?.text, "Editing a.swift")
        s.status = .done
        XCTAssertNil(s.liveLine)
    }

    /// Memory only: the saved list has no live line, and every other field still round-trips.
    func testTheLiveLineIsNeverSaved() throws {
        var s = Session(id: "s1", title: "Migrate billing", cwd: "/tmp/billing", appBundle: "com.example.term",
                        termProgram: "x", status: .waiting, since: t0, lastUpdate: t0)
        s.titleSource = .claude
        s.entrypoint = "cli"
        s.url = "https://example.com/c/1"
        s.sourceOverride = "Chrome"
        s.account = "you@work.com"
        s.configDir = "/tmp/cfg"
        s.dataDir = "/tmp/data"
        s.desktopKey = "desktop-1"
        s.unseen = true
        s.hooked = true
        s.pinned = true
        s.failed = true
        s.live = .allow("Bash", "npm test --token-in-memory-only")
        let data = try JSONEncoder().encode(s)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("npm test"))
        XCTAssertFalse(json.contains("live"))
        let back = try JSONDecoder().decode(Session.self, from: data)
        XCTAssertNil(back.live)
        var expected = s
        expected.live = nil
        XCTAssertEqual(back, expected)
    }
}

/// The round button's words for VoiceOver: the counts, and what the resting sessions ask.
final class WidgetSpeechTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ id: String, _ status: SessionStatus, _ live: LiveText? = nil) -> Session {
        var s = Session(id: id, title: id, cwd: "/tmp/\(id)", appBundle: "", termProgram: "", status: status,
                        since: t0, lastUpdate: t0)
        s.live = live
        return s
    }

    func testSaysWhatTheWaitingSessionsAsk() {
        let sessions = [session("a", .waiting, .allow("Bash", "npm test")), session("b", .thinking, .doing("Editing", "a.swift", file: true))]
        XCTAssertEqual(WidgetSpeech.summary(sessions: sessions, working: 3, unseen: 2),
                       "1 needs you: Allow Bash: npm test, 3 working, 2 changed since you last looked")
    }

    func testCountsEveryWaitingSessionButSpeaksAtMostThreeAsks() {
        let sessions = (1...5).map { session("s\($0)", .waiting, $0 == 2 ? nil : .allow("Bash", "make t\($0)")) }
        XCTAssertEqual(WidgetSpeech.summary(sessions: sessions, working: 0, unseen: 0),
                       "5 need you: Allow Bash: make t1; Allow Bash: make t3")
        XCTAssertEqual(WidgetSpeech.summary(sessions: [], working: 0, unseen: 0), "Nothing new")
        XCTAssertEqual(WidgetSpeech.summary(sessions: [session("a", .waiting)], working: 1, unseen: 0), "1 needs you, 1 working")
    }
}

/// A notice that asked something of you goes once its session stops waiting. Made-up sessions only.
final class AnsweredNoticeTests: XCTestCase {
    private func session(_ id: String, _ status: SessionStatus) -> Session {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        return Session(id: id, title: id, cwd: "", appBundle: "", termProgram: "", status: status, since: t, lastUpdate: t)
    }

    func testOnlyAskNoticesWhoseSessionNoLongerWaitsGo() {
        let ask = ToastItem(session: session("a", .waiting), text: "Needs you")
        let still = ToastItem(session: session("b", .waiting), text: "Needs you")
        let done = ToastItem(session: session("c", .done), text: "Done")
        let now = [session("a", .thinking), session("b", .waiting), session("c", .done)]
        XCTAssertEqual(ToastItem.answered([ask, still, done], in: now), [ask.id])
        // A session that is gone: its ask goes too.
        XCTAssertEqual(ToastItem.answered([still], in: []), [still.id])
    }
}

import XCTest
@testable import Juggle

/// Codex approvals (spec §4.3), and the ship rule: no false "Needs you". Each fixture is a made-up Codex
/// session file written to a throwaway folder; nothing comes from a real session.
final class CodexApprovalTests: XCTestCase {
    private var folder: URL!
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("juggle-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func stamp(_ seconds: Double) -> String { ChatGPTWatcher.iso.string(from: start.addingTimeInterval(seconds)) }

    private func event(_ type: String, at s: Double) -> String {
        #"{"timestamp":"\#(stamp(s))","type":"event_msg","payload":{"type":"\#(type)","turn_id":"turn-1"}}"#
    }

    private func context(_ reviewer: String?, at s: Double) -> String {
        let r = reviewer.map { #","approvals_reviewer":"\#($0)""# } ?? ""
        return #"{"timestamp":"\#(stamp(s))","type":"turn_context","payload":{"cwd":"/tmp/demo","approval_policy":"on-request"\#(r)}}"#
    }

    /// A "response_item" line with this payload.
    private func item(_ payload: String, at s: Double) -> String {
        #"{"timestamp":"\#(stamp(s))","type":"response_item","payload":\#(payload)}"#
    }

    private func command(_ id: String, _ cmd: String, at s: Double) -> String {
        let args = #"{\"cmd\":\"\#(cmd)\"}"#
        return item(#"{"type":"function_call","name":"exec_command","arguments":"\#(args)","call_id":"\#(id)"}"#, at: s)
    }

    private func output(_ id: String, at s: Double) -> String {
        item(#"{"type":"function_call_output","call_id":"\#(id)","output":"test result: ok"}"#, at: s)
    }

    /// Writes a session file and reads its turn back the way the watcher does.
    private func turn(_ lines: [String]) throws -> CodexTurn? {
        let file = folder.appendingPathComponent("rollout-2026-12-18T10-00-00-0b5c3d2e-1111-4a2b-9c3d-123456789abc.jsonl")
        let meta = #"{"timestamp":"\#(stamp(0))","type":"session_meta","payload":{"id":"0b5c3d2e-1111-4a2b-9c3d-123456789abc"}}"#
        try ([meta] + lines).joined(separator: "\n").appending("\n").write(to: file, atomically: true, encoding: .utf8)
        return CodexRollout.turn(in: file)
    }

    private func request(at s: Double) -> CodexRequest {
        CodexRequest(at: start.addingTimeInterval(s), ask: CodexWording.ask(tool: "Bash", input: nil))
    }

    private func judge(_ r: CodexRequest, _ t: CodexTurn?, at s: Double) -> CodexApproval.Verdict {
        var r = r
        return CodexApproval.judge(&r, turn: t, now: start.addingTimeInterval(s))
    }

    // MARK: - The four fixtures of the ship rule

    func testWaitingForAnApprovalNeedsYou() throws {
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo test", at: 2)])
        XCTAssertEqual(t?.running, true)
        XCTAssertEqual(t?.openCalls.map(\.id), ["call_1"])
        XCTAssertEqual(t?.activity?.text, "Running cargo test")
        XCTAssertEqual(judge(request(at: 2.5), t, at: 4), .notYet) // an answer within 6 s never shows
        XCTAssertEqual(judge(request(at: 2.5), t, at: 10), .waiting)
    }

    func testTheSameCallWithItsOutputDoesNot() throws {
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo test", at: 2),
                          output("call_1", at: 5)])
        XCTAssertEqual(t?.openCalls, [])
        XCTAssertEqual(judge(request(at: 2.5), t, at: 10), .over)
    }

    func testAnAutoApprovedCallRunningAMinuteDoesNot() throws {
        // Its approvals go to an automatic reviewer: whatever the hook says, the user is not asked.
        let auto = try turn([event("task_started", at: 1), context("guardian_subagent", at: 1),
                             command("call_1", "cargo bench", at: 2)])
        XCTAssertEqual(auto?.running, true)
        XCTAssertEqual(judge(request(at: 2.5), auto, at: 62), .over)
        // No request at all (approved by its rules, so Codex never asked): the open call alone never waits.
        let ruled = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo bench", at: 2)])
        XCTAssertEqual(ruled?.asking, false)
        XCTAssertEqual(ruled?.activity?.text, "Running cargo bench")
    }

    func testAnAbortedTurnDoesNot() throws {
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo test", at: 2),
                          event("turn_aborted", at: 20)])
        XCTAssertEqual(t?.running, false)
        XCTAssertEqual(t?.openCalls, [])
        XCTAssertEqual(judge(request(at: 2.5), t, at: 30), .over)
        let done = try turn([event("task_started", at: 1), command("call_1", "cargo test", at: 2), output("call_1", at: 9),
                             event("task_complete", at: 10)])
        XCTAssertEqual(judge(request(at: 2.5), done, at: 30), .over)
    }

    // MARK: - More of the rule

    func testAnOlderFileWithoutAReviewerCountsAsTheUsers() throws {
        let t = try turn([event("task_started", at: 1), context(nil, at: 1), command("call_1", "make", at: 2)])
        XCTAssertNil(t?.reviewer)
        XCTAssertEqual(judge(request(at: 3), t, at: 12), .waiting)
    }

    func testTheRequestLinksToTheCallItCameWith() throws {
        // call_1 was answered; call_2 came after the request: the request was about call_1.
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo test", at: 2),
                          output("call_1", at: 9), command("call_2", "cargo build", at: 10)])
        var r = request(at: 3)
        XCTAssertEqual(CodexApproval.judge(&r, turn: t, now: start.addingTimeInterval(12)), .over)
        // Linked by the hook's own call id.
        var linked = request(at: 11)
        linked.callId = "call_2"
        XCTAssertEqual(CodexApproval.judge(&linked, turn: t, now: start.addingTimeInterval(20)), .waiting)
    }

    func testAnAnswerAtOnceThenALongAutoApprovedCallDoesNot() throws {
        // Answered within a second; the next call (approved by the rules, no question) runs a minute.
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "git status", at: 2),
                          output("call_1", at: 3.5), command("call_2", "cargo build --release", at: 4)])
        XCTAssertEqual(judge(request(at: 2.5), t, at: 10), .over)
        XCTAssertEqual(judge(request(at: 2.5), t, at: 60), .over)
    }

    func testALongCallBesideTheAnsweredOneDoesNot() throws {
        // Two calls at once: the one asked about was answered and ended, the other runs on with no question.
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo build", at: 2),
                          command("call_2", "curl example.com", at: 2), output("call_2", at: 4)])
        XCTAssertEqual(judge(request(at: 2.5), t, at: 30), .over)
    }

    func testWithSeveralCallsOpenItWaitsOnlyWhileAllAre() throws {
        let both = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "make", at: 2),
                             command("call_2", "make check", at: 2)])
        XCTAssertEqual(judge(request(at: 2.5), both, at: 3), .notYet)
        XCTAssertEqual(judge(request(at: 2.5), both, at: 10), .waiting)
        // One of them ended: it may have been the one asked about.
        let one = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "make", at: 2),
                            command("call_2", "make check", at: 2), output("call_1", at: 12)])
        XCTAssertEqual(judge(request(at: 2.5), one, at: 13), .over)
        // A call of an earlier step, ended before the request, is not one it can be about.
        let earlier = try turn([event("task_started", at: 1), context("user", at: 1), command("call_0", "ls", at: 2),
                                output("call_0", at: 3), command("call_1", "make", at: 5)])
        XCTAssertEqual(earlier?.calls.map(\.id), ["call_0", "call_1"])
        XCTAssertEqual(earlier?.calls.first?.ended, start.addingTimeInterval(3))
        XCTAssertEqual(judge(request(at: 5.5), earlier, at: 15), .waiting)
    }

    func testATurnCutOffWithoutAnEndStopsAsking() throws {
        // Codex was quit while it waited: the file never says the turn ended. Once the watcher stops counting
        // the session as working, neither the question nor the approval shows.
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "make", at: 2),
                          item(#"{"type":"function_call","name":"request_user_input","arguments":"{}","call_id":"q1"}"#, at: 3)])
        XCTAssertEqual(t?.asking, true)
        XCTAssertEqual(CodexApproval.alive(t, thinking: true), t)
        let cut = CodexApproval.alive(t, thinking: false)
        XCTAssertEqual(cut?.asking, false)
        XCTAssertEqual(judge(request(at: 2.5), cut, at: 4000), .over)
    }

    func testAStaleReadingWaitsForTheFileInsteadOfDroppingTheRequest() throws {
        // The last thing read is an earlier turn's end: the file was read before this turn began.
        let earlier = try turn([event("task_started", at: 1), event("task_complete", at: 2)])
        XCTAssertEqual(judge(request(at: 30), earlier, at: 33), .notYet)
        XCTAssertEqual(judge(request(at: 30), earlier, at: 95), .over)
    }

    /// Known limit (spec §4.2): Codex writes nothing when you approve, so a call you approved stays
    /// "Needs you" until its output line, its PostToolUse, or the turn's end.
    func testKnownLimit_AnApprovedCallStillRunningLooksUnanswered() throws {
        let t = try turn([event("task_started", at: 1), context("user", at: 1), command("call_1", "cargo test", at: 2)])
        XCTAssertEqual(judge(request(at: 2.5), t, at: 120), .waiting)
    }

    func testAQuestionToTheUserWaitsForThem() throws {
        let ask = item(#"{"type":"function_call","name":"request_user_input","arguments":"{}","call_id":"call_q"}"#, at: 2)
        XCTAssertEqual(try turn([event("task_started", at: 1), ask])?.asking, true)
        XCTAssertEqual(try turn([event("task_started", at: 1), ask, output("call_q", at: 3)])?.asking, false)
    }

    // MARK: - Activity from the session file

    func testActivityOfOtherCalls() throws {
        let patch = #"*** Begin Patch\n*** Update File: src/parser.rs\n@@\n-secret\n+line\n*** End Patch"#
        let edit = item(#"{"type":"custom_tool_call","name":"apply_patch","input":"\#(patch)","call_id":"c1"}"#, at: 2)
        XCTAssertEqual(try turn([event("task_started", at: 1), edit])?.activity?.text, "Editing parser.rs")
        let shell = item(#"{"type":"local_shell_call","call_id":"c2","status":"in_progress","action":"#
                         + #"{"type":"exec","command":["bash","-lc","cargo test --release"]}}"#, at: 2)
        XCTAssertEqual(try turn([event("task_started", at: 1), shell])?.activity?.text, "Running cargo test")
        let plan = item(#"{"type":"function_call","name":"update_plan","arguments":"{}","call_id":"c3"}"#, at: 3)
        let t = try turn([event("task_started", at: 1), shell, plan])
        XCTAssertEqual(t?.activity?.text, "Running cargo test") // a plan update keeps the line
        let mcp = item(#"{"type":"function_call","name":"list_issues","namespace":"linear","arguments":"{}","call_id":"c4"}"#, at: 2)
        XCTAssertEqual(try turn([event("task_started", at: 1), mcp])?.activity?.text, "Using Linear")
        let search = item(#"{"type":"web_search_call","status":"completed","action":{"type":"search","query":"private"}}"#, at: 2)
        XCTAssertEqual(try turn([event("task_started", at: 1), search])?.activity?.text, "Searching the web")
        XCTAssertNil(try turn([event("task_started", at: 1), search, output("c9", at: 3)])?.activity)
    }

    func testTheHookNamesTheSessionByItsFile() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var p = try decoder.decode(HookPayload.self, from: Data(#"{"session_id": "0B5C3D2E-1111-4A2B-9C3D-123456789ABC"}"#.utf8))
        XCTAssertEqual(SessionStore.codexThread(p), "0b5c3d2e-1111-4a2b-9c3d-123456789abc")
        p.transcriptPath = "/tmp/sessions/2026/12/18/rollout-2026-12-18T10-00-00-0b5c3d2e-1111-4a2b-9c3d-123456789abd.jsonl"
        XCTAssertEqual(SessionStore.codexThread(p), "0b5c3d2e-1111-4a2b-9c3d-123456789abd")
        p.transcriptPath = nil
        p.sessionId = "../../etc"
        XCTAssertNil(SessionStore.codexThread(p))
    }
}

import XCTest
@testable import Juggle

/// The live line's words (spec §1.4): what the store makes of a tool call. Made-up commands and paths only.
final class LiveWordingTests: XCTestCase {
    private func input(_ json: String) -> ToolInput {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return (try? decoder.decode(ToolInput.self, from: Data(json.utf8))) ?? ToolInput()
    }

    private func ask(_ tool: String, _ json: String = "{}") -> String { LiveWording.ask(tool: tool, input: input(json)).text }
    private func doing(_ tool: String, _ json: String = "{}", alike: Int = 1) -> String? {
        LiveWording.activity(tool: tool, input: input(json), alike: alike)?.text
    }

    // MARK: - Asks

    func testAsksName_theToolAndItsObject() {
        XCTAssertEqual(ask("Bash", #"{"command": "npm test"}"#), "Allow Bash: npm test?")
        XCTAssertEqual(ask("Bash", #"{"command": "rm -rf build"}"#), "Allow Bash: rm -rf build?") // flags matter
        XCTAssertEqual(ask("Edit", #"{"file_path": "/Users/you/code/api/RateLimiter.swift"}"#), "Allow Edit: RateLimiter.swift?")
        XCTAssertEqual(ask("MultiEdit", #"{"file_path": "/tmp/a/b.swift"}"#), "Allow Edit: b.swift?")
        XCTAssertEqual(ask("Write", #"{"file_path": "/tmp/notes.md"}"#), "Allow Write: notes.md?")
        XCTAssertEqual(ask("Read", #"{"file_path": "/etc/ssh/sshd_config"}"#), "Allow Read: ssh/sshd_config?")
        XCTAssertEqual(ask("WebFetch", #"{"url": "https://docs.example.com/a?b=c", "prompt": "secret plans"}"#),
                       "Allow WebFetch: docs.example.com?")
        XCTAssertEqual(ask("WebSearch", #"{"query": "my private question"}"#), "Allow web search?")
        XCTAssertEqual(ask("mcp__github__create_issue", #"{"title": "x"}"#), "Allow GitHub: create issue?")
        XCTAssertEqual(ask("Agent", #"{"description": "Audit billing events", "prompt": "long"}"#), "Allow agent: Audit billing events?")
        XCTAssertEqual(ask("Skill", #"{"skill": "pdf"}"#), "Allow the pdf skill?")
        XCTAssertEqual(ask("FancyNewTool", #"{"x": 1}"#), "Allow FancyNewTool?")
        XCTAssertEqual(ask("Bash", #""not an object""#), "Allow Bash?")
        XCTAssertEqual(ask("ExitPlanMode", #"{"plan": "the whole plan"}"#), "Approve the plan?")
    }

    func testAQuestionKeepsItsQuestionMarkAndSaysHowManyMore() {
        let one = ask("AskUserQuestion", #"{"questions": [{"question": "Which auth provider should we use?"}]}"#)
        XCTAssertEqual(one, "Which auth provider should we use?")
        let many = ask("AskUserQuestion", #"{"questions": [{"question": "Ship it?"}, {"question": "Now?"}, {"question": "Here?"}]}"#)
        XCTAssertEqual(many, "Ship it? (+2 more)")
        let long = LiveWording.ask(tool: "AskUserQuestion", input: input(
            #"{"questions": [{"question": "Which auth provider should we use for the admin dashboard and the public API?"}]}"#))
        XCTAssertTrue(long.cut)
        XCTAssertLessThanOrEqual(long.object.count, LiveWording.questionCap)
        XCTAssertEqual(long.suffix, "?")
        XCTAssertEqual(long.gist, "Has a question")
    }

    func testALongCommandIsCutAtAWordWithinTheAsksCap() {
        let a = LiveWording.ask(tool: "Bash", input: input(#"{"command": "find . -name *.o -mtime +30 -exec rm {} \\;"}"#))
        XCTAssertEqual(a.lead, "Allow Bash:")
        XCTAssertEqual(a.object, "find . -name *.o -mtime +30 -exec rm")
        XCTAssertTrue(a.cut)
        XCTAssertLessThanOrEqual(("Allow Bash: " + a.object).count, LiveWording.askCap)
        XCTAssertEqual(a.text, "Allow Bash: find . -name *.o -mtime +30 -exec rm…?")
        XCTAssertEqual(a.gist, "Allow Bash?")
    }

    func testCommandsLoseTheirSecrets() {
        XCTAssertEqual(CommandPhrase.forAsk("API_KEY=abc123 npm run deploy"), "npm run deploy")
        XCTAssertEqual(CommandPhrase.forAsk(#"curl -H "Authorization: Bearer x" https://api.example.com/v1/items"#),
                       "curl -H api.example.com")
        XCTAssertEqual(CommandPhrase.forAsk("curl -u you:hunter2 https://example.com"), "curl -u example.com")
        XCTAssertEqual(CommandPhrase.forAsk("deploy --token sekrit --env prod"), "deploy --token --env prod")
        XCTAssertEqual(CommandPhrase.forAsk("deploy --token=sekrit"), "deploy")
        XCTAssertEqual(CommandPhrase.forAsk("tool password=hunter2 run"), "tool run")
        XCTAssertEqual(CommandPhrase.forAsk("gh auth login --with-token ghp_abcdefghijklmnopqrstuvwxyz0123"),
                       "gh auth login --with-token •••")
        XCTAssertEqual(CommandPhrase.forAsk(#"git commit -m "Fix the thing""#), "git commit -m …")
        XCTAssertEqual(CommandPhrase.forAsk("mkdir -p build"), "mkdir -p build") // -p is a password only for logins
        XCTAssertEqual(CommandPhrase.forAsk("cat /Users/you/code/x.txt"), "cat ~/code/x.txt")
        XCTAssertEqual(CommandPhrase.forAsk("echo \u{1B}[31mred\u{1B}[0m\nsecond line"), "echo red")
        // NAME=value anywhere, a URL after "=", what runs inside, and secrets stuck to their flags.
        XCTAssertEqual(CommandPhrase.forAsk("docker run -e DB_URL=postgres://u:pw@host/db img"), "docker run -e img")
        XCTAssertEqual(CommandPhrase.forAsk("tool --url=https://u:tok@example.com/x"), "tool --url=example.com")
        XCTAssertEqual(CommandPhrase.forAsk("echo $(curl -u me:pw https://x.io)"), "echo $(…)")
        XCTAssertEqual(CommandPhrase.forAsk("echo `curl -u me:pw https://x.io` done"), "echo `…` done")
        XCTAssertEqual(CommandPhrase.forAsk("diff <(cat a) b"), "diff … b")
        XCTAssertEqual(CommandPhrase.forAsk("mysql -psecret -uroot db"), "mysql -p -u db")
        XCTAssertEqual(CommandPhrase.forAsk("curl -ume:pw https://example.com"), "curl -u example.com")
        XCTAssertEqual(CommandPhrase.forAsk("deploy --env=prod"), "deploy --env=prod")
        // After a `login` subcommand, -u and -p are a user and a password, whatever the program.
        XCTAssertEqual(CommandPhrase.forAsk("docker login -u me -p hunter2 registry.io"), "docker login -u -p registry.io")
        XCTAssertEqual(CommandPhrase.forAsk("podman login -p hunter2 quay.io"), "podman login -p quay.io")
        XCTAssertEqual(CommandPhrase.forAsk("docker login -phunter2 registry.io"), "docker login -p registry.io")
        XCTAssertEqual(CommandPhrase.forAsk("helm registry login -u me -p hunter2 r.io"), "helm registry login -u -p r.io")
        // Not elsewhere, nor after the command that logged in.
        XCTAssertEqual(CommandPhrase.forAsk("git push -u origin main"), "git push -u origin main")
        XCTAssertEqual(CommandPhrase.forAsk("docker login -p pw r.io && mkdir -p build"), "docker login -p r.io && mkdir -p build")
        // And the activity line, which names a command in three words at most.
        XCTAssertEqual(CommandPhrase.activity("curl -u me:pw https://example.com").text, "Fetching example.com")
        XCTAssertEqual(CommandPhrase.activity("echo $(curl -u me:pw https://x.io)").text, "Running echo")
        XCTAssertEqual(CommandPhrase.activity("psql -U you -p 5432 mydb").text, "Running psql you mydb")
        XCTAssertEqual(CommandPhrase.activity("podman login -p hunter2 quay.io").text, "Running podman login quay.io")
        XCTAssertEqual(CommandPhrase.activity("docker login -u me -p hunter2 r.io").text, "Running docker login r.io")
    }

    func testMessagesAndNothingUsable() {
        XCTAssertEqual(LiveWording.ask(fromMessage: "Claude needs your permission to use Bash")?.text, "Allow Bash?")
        XCTAssertNil(LiveWording.ask(fromMessage: "Claude is waiting for your input"))
        XCTAssertEqual(LiveWording.elicitation(server: "github", message: "Pick a repository", url: false).text,
                       "GitHub asks: Pick a repository")
        XCTAssertEqual(LiveWording.elicitation(server: "github", message: "https://x", url: true).text,
                       "GitHub wants you to open a link")
    }

    // MARK: - Activity

    func testActivityPhrases() {
        XCTAssertEqual(doing("Edit", #"{"file_path": "/x/RateLimiter.swift", "old_string": "a", "new_string": "b"}"#),
                       "Editing RateLimiter.swift")
        XCTAssertEqual(doing("Write", #"{"file_path": "/x/api/index.ts", "content": "secret"}"#), "Writing api/index.ts")
        XCTAssertEqual(doing("Read", #"{"file_path": "/x/a.swift"}"#), "Reading a.swift")
        XCTAssertEqual(doing("Read", #"{"file_path": "/x/a.swift"}"#, alike: 3), "Reading 3 files")
        XCTAssertEqual(doing("Grep", #"{"pattern": "password"}"#), "Searching the code")
        XCTAssertEqual(doing("Glob", #"{"pattern": "**/*.swift"}"#), "Searching the code")
        XCTAssertEqual(doing("WebSearch", #"{"query": "q"}"#), "Searching the web")
        XCTAssertEqual(doing("WebFetch", #"{"url": "https://www.example.com/page"}"#), "Reading example.com")
        XCTAssertEqual(doing("Agent", #"{"description": "Audit billing events against the new ledger"}"#),
                       "Agent: Audit billing events against the new…")
        XCTAssertEqual(doing("Agent", #"{"description": "x"}"#, alike: 2), "Running 2 agents")
        XCTAssertEqual(doing("Skill", #"{"skill": "pdf"}"#), "Using the pdf skill")
        XCTAssertEqual(doing("mcp__linear__list_issues"), "Using Linear")
        XCTAssertEqual(doing("EnterPlanMode"), "Planning")
        XCTAssertEqual(doing("NotebookRead"), "Using Notebook Read")
        XCTAssertNil(doing("TodoWrite", #"{"todos": []}"#))
        XCTAssertNil(doing("TaskUpdate"))
        XCTAssertNil(doing("ToolSearch"))
    }

    private func running(_ command: String, background: Bool = false) -> String {
        CommandPhrase.activity(command, background: background).text
    }

    func testCommandActivity() {
        XCTAssertEqual(running("npm test"), "Running npm test")
        XCTAssertEqual(running("swift build"), "Running swift build")
        XCTAssertEqual(running("bash scripts/check.sh unit"), "Running check.sh unit")
        XCTAssertEqual(running("cd ~/code/api && NODE_ENV=test npm test -- --coverage | tee out.txt"), "Running npm test")
        XCTAssertEqual(running("sudo timeout 60 make install"), "Running make install")
        XCTAssertEqual(running("bash -c 'cd x && cargo test'"), "Running cargo test")
        XCTAssertEqual(running("cat Package.swift"), "Reading Package.swift")
        XCTAssertEqual(running("sed -n 1,20p Sources/App/main.swift"), "Reading main.swift")
        XCTAssertEqual(running("rg -n password src"), "Searching the code")
        XCTAssertEqual(running("git grep TODO"), "Searching the code")
        XCTAssertEqual(running("ls -la"), "Listing files")
        XCTAssertEqual(running("tail -f /var/log/app.log"), "Watching app.log")
        XCTAssertEqual(running("git status"), "Checking git")
        XCTAssertEqual(running(#"git commit -m "secret message""#), "Committing")
        XCTAssertEqual(running("git push origin main"), "Pushing")
        XCTAssertEqual(running("git switch -c topic"), "Switching branch")
        XCTAssertEqual(running("gh pr create --fill"), "Opening a pull request")
        XCTAssertEqual(running("gh run list"), "Checking GitHub")
        XCTAssertEqual(running("curl -s https://api.example.com/v1?token=abc"), "Fetching api.example.com")
        XCTAssertEqual(running("sleep 30"), "Waiting")
        XCTAssertEqual(running("rm -rf build"), "Removing files")
        XCTAssertEqual(running("cat <<'EOF' > x\nhello\nEOF"), "Running a script")
        XCTAssertEqual(running("npm run dev", background: true), "Starting npm run dev")
        XCTAssertEqual(running("deploy --token=abc $HOME \"quoted words\" https://x.io target"), "Running deploy target")
        XCTAssertLessThanOrEqual(CommandPhrase.activity("averyveryverylongprogramname anotherverylongargument").object.count, 28)
    }

    // MARK: - Cleaning and caps

    func testCapsCutAtAWordAndMarkTheCut() {
        XCTAssertEqual(LiveWording.cap("short", 10).text, "short")
        XCTAssertFalse(LiveWording.cap("short", 10).cut)
        let c = LiveWording.cap("Audit billing events against the new ledger", 40)
        XCTAssertEqual(c.text, "Audit billing events against the new")
        XCTAssertTrue(c.cut)
        XCTAssertEqual(LiveText.endOfCut("-exec rm {} *"[...]), "-exec rm…")
        XCTAssertNil(LiveText.endOfCut("*.-"[...]))
    }

    func testFileNames() {
        XCTAssertEqual(LiveWording.fileName("/Users/you/code/api/src/index.ts"), "src/index.ts")
        XCTAssertEqual(LiveWording.fileName("/Users/you/README.md"), "README.md") // never the user's name
        XCTAssertEqual(LiveWording.fileName("/x/y/Package.swift"), "Package.swift")
    }

    // MARK: - Codex

    private func codex(_ tool: String, _ json: String) -> String { CodexWording.ask(tool: tool, input: input(json)).text }

    func testCodexAsks() {
        XCTAssertEqual(codex("Bash", #"{"command": "cargo test"}"#), "Allow command: cargo test?")
        XCTAssertEqual(codex("Bash", #"{"command": "bash -lc 'cargo test --all'"}"#), "Allow command: cargo test --all?")
        XCTAssertEqual(codex("Bash", #"{"command": "curl crates.io", "description": "network-access crates.io"}"#),
                       "Allow network: crates.io?")
        XCTAssertEqual(codex("apply_patch", #"{"command": "*** Begin Patch\n*** Update File: src/parser.rs\n+secret line\n*** End Patch"}"#),
                       "Allow edit: parser.rs?")
        XCTAssertEqual(codex("apply_patch", #"{"command": "*** Update File: a.rs\n*** Add File: b.rs\n*** Delete File: c.rs"}"#),
                       "Allow edits: 3 files?")
        XCTAssertEqual(codex("write_stdin", #"{"chars": "my password", "session_id": 3}"#), "Allow typing into a running command?")
        XCTAssertEqual(codex("mcp__github__create_issue", #"{"title": "x"}"#), "Allow GitHub: create issue?")
        XCTAssertEqual(codex("request_permissions", #"{"reason": "x"}"#), "Allow more access?")
    }

    /// The payload's tool_input can be anything (an MCP tool's arguments): the event still reads.
    func testHostileShapesStillDecode() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        for toolInput in [#"[1, 2]"#, #""text""#, #"{"command": 3, "file_path": {"a": 1}, "questions": "x"}"#, #"null"#,
                          #"{"questions": [1, {"question": 2}, {"question": "ok?"}]}"#] {
            let body = #"{"hook_event_name": "PreToolUse", "session_id": "s1", "tool_name": "Bash", "tool_input": \#(toolInput)}"#
            let p = try decoder.decode(HookPayload.self, from: Data(body.utf8))
            XCTAssertEqual(p.sessionId, "s1")
        }
    }
}

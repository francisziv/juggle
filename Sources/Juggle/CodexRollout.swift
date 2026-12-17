import Foundation

/// Where a Codex session's turn stands, read from its session file (~/.codex/sessions/…/rollout-…-<id>.jsonl):
/// whether a turn runs, who answers its approvals, the tool calls that have no output yet, and what the
/// newest of them is doing. Only the lines' types, call ids, tool names and the few arguments the live
/// line names are read; nothing is kept.
///
/// The file can't say that Codex waits for an approval (Codex keeps that in memory): a call is written
/// when the model makes it, before it runs or asks. That comes from Codex's PermissionRequest hook
/// (`CodexApproval`).
struct CodexTurn: Equatable {
    struct Call: Equatable {
        let id: String
        let at: Date
    }

    /// A turn started and has not completed or been aborted.
    var running = false
    /// When the last turn started, completed or was aborted.
    var date = Date.distantPast
    /// The latest turn context's `approvals_reviewer` ("user", or an automatic reviewer); nil in older files.
    var reviewer: String?
    /// Calls of the running turn with no output yet, oldest first.
    var openCalls: [Call] = []
    /// What the newest open call is doing ("Running cargo test"), if it says.
    var activity: LiveText?
    /// The newest open call is bookkeeping (a plan update, typing into a command): keep the phrase shown.
    var keepsPhrase = false
    /// Codex asked the user something (`request_user_input`) and has no answer yet.
    var asking = false

    /// Approvals go to the person at the keyboard (an older file doesn't say: then they do).
    var reviewedByUser: Bool { reviewer == nil || reviewer == "user" }
}

enum CodexRollout {
    /// The turn as the last lines of a session file tell it; nil when they hold no turn at all.
    /// `lines` are the file's lines, oldest first.
    static func turn<Lines: BidirectionalCollection>(lines: Lines) -> CodexTurn? where Lines.Element == Data {
        var turn = CodexTurn()
        var found = false
        var outputs = Set<String>()
        var open: [CodexTurn.Call] = [] // newest first
        var newest: (LiveText?, Bool)? // the newest open call's phrase (and whether it keeps the last one)
        var lastItem = true
        for line in lines.reversed() {
            if line.range(of: Data(#""turn_context""#.utf8)) != nil, turn.reviewer == nil,
               let json = object(line), json["type"] as? String == "turn_context" {
                turn.reviewer = (json["payload"] as? [String: Any])?["approvals_reviewer"] as? String
                if found { break }
                continue
            }
            if found { continue } // (only a turn context is still looked for, before the turn's start)
            if line.range(of: Data(#""event_msg""#.utf8)) != nil {
                guard let json = object(line), json["type"] as? String == "event_msg",
                      let type = (json["payload"] as? [String: Any])?["type"] as? String,
                      ["task_started", "task_complete", "turn_aborted"].contains(type) else { continue }
                found = true
                turn.running = type == "task_started"
                turn.date = (json["timestamp"] as? String).flatMap(ChatGPTWatcher.iso.date(from:)) ?? .distantPast
                if !turn.running || turn.reviewer != nil { break }
                continue
            }
            guard line.range(of: Data(#""response_item""#.utf8)) != nil else { continue }
            if let id = outputCallId(line) {
                outputs.insert(id)
                lastItem = false
                continue
            }
            guard let json = object(line), json["type"] as? String == "response_item",
                  let payload = json["payload"] as? [String: Any], let type = payload["type"] as? String else { continue }
            let at = (json["timestamp"] as? String).flatMap(ChatGPTWatcher.iso.date(from:)) ?? .distantPast
            if type == "web_search_call" {
                // (It has no output line: it counts only while nothing came after it.)
                if lastItem, newest == nil { newest = (CodexWording.activity(payload), false) }
                lastItem = false
                continue
            }
            lastItem = false
            guard let id = payload["call_id"] as? String, !outputs.contains(id),
                  ["function_call", "custom_tool_call", "local_shell_call"].contains(type) else { continue }
            open.append(CodexTurn.Call(id: id, at: at))
            if payload["name"] as? String == "request_user_input" { turn.asking = true }
            if newest == nil || newest?.1 == true {
                let keep = CodexWording.keepsPhrase(payload)
                if newest == nil || !keep { newest = (keep ? nil : CodexWording.activity(payload), keep) }
            }
        }
        guard found else { return nil }
        if turn.running {
            turn.openCalls = open.reversed()
            turn.activity = newest?.0
            turn.keepsPhrase = newest?.1 ?? false
        } else {
            turn.asking = false
        }
        return turn
    }

    /// The turn of a session file, read from its end (most of a file is long messages, so that is
    /// cheap); nil when its last lines hold no turn.
    static func turn(in file: URL) -> CodexTurn? {
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        for window in [UInt64(256 << 10), UInt64(8 << 20)] {
            try? handle.seek(toOffset: size > window ? size - window : 0)
            guard let data = try? handle.readToEnd() else { return nil }
            var lines = data.split(separator: UInt8(ascii: "\n"))
            if size > window, !lines.isEmpty { lines.removeFirst() } // (a part of a line)
            if let turn = turn(lines: lines) { return turn }
            if size <= window { break }
        }
        return nil
    }

    private static func object(_ line: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
    }

    /// The call id of an output line, read from its start (an output can be megabytes of text).
    private static func outputCallId(_ line: Data) -> String? {
        let head = String(decoding: line.prefix(600), as: UTF8.self)
        guard head.contains(#"_output""#) || head.contains(#"_output" "#),
              head.range(of: #""type"\s*:\s*"(function_call_output|custom_tool_call_output|local_shell_call_output)""#,
                         options: .regularExpression) != nil,
              let r = head.range(of: #""call_id"\s*:\s*"[^"]+""#, options: .regularExpression) else { return nil }
        let field = head[r]
        guard let open = field.dropLast().lastIndex(of: "\"") else { return nil }
        return String(field[field.index(after: open)..<field.index(before: field.endIndex)])
    }
}

/// The words for Codex: what it asks you to allow (from its PermissionRequest hook) and what a call in
/// its session file is doing.
enum CodexWording {
    /// What a Codex approval asks: "Allow command: cargo test?", "Allow edit: parser.rs?".
    static func ask(tool: String, input: ToolInput?) -> LiveText {
        let input = input ?? ToolInput()
        func object(_ lead: String, _ raw: String, middle: Bool = false) -> LiveText {
            let (text, cut) = LiveWording.cap(raw, max(LiveWording.askCap - "Allow \(lead): ".count, 8))
            return text.isEmpty ? .allow(lead) : .allow(lead, text, cut: cut, middle: middle && !cut)
        }
        switch tool {
        case "Bash", "exec_command", "shell", "shell_command", "local_shell":
            if let d = input.description, d.hasPrefix("network-access ") {
                let target = LiveWording.clean(String(d.dropFirst("network-access ".count)))
                let host = CommandPhrase.host(target) ?? CommandPhrase.host("https://" + target) ?? target
                return host.isEmpty ? .allow("network") : object("network", host)
            }
            guard let command = input.command else { return .allow("command") }
            return object("command", CommandPhrase.forAsk(unwrapped(command)))
        case "apply_patch":
            let files = patchFiles(input.command ?? "")
            switch files.count {
            case 0: return .allow("edits")
            case 1: return object("edit", LiveWording.fileName(files[0].path), middle: true)
            default: return .allow("edits", "\(files.count) files")
            }
        case "write_stdin": return .asking("Allow typing into a running command?")
        case "request_permissions": return .asking("Allow more access?")
        case "spawn_agent": return .allow("agent")
        default:
            if let (server, name) = LiveWording.mcp(tool) { return name.isEmpty ? .allow(server) : object(server, name) }
            return .allow(LiveWording.toolWords(tool))
        }
    }

    /// `bash -lc 'cargo test'` → `cargo test`: the command the model wrote, not the shell around it.
    static func unwrapped(_ command: String) -> String {
        let t = CommandPhrase.tokens(LiveWording.clean(command))
        guard t.count == 3, ["bash", "sh", "zsh"].contains((t[0].text as NSString).lastPathComponent),
              ["-c", "-lc", "-ic"].contains(t[1].text) else { return command }
        return t[2].text
    }

    /// The files a patch touches, from its "*** Update/Add/Delete File:" lines only.
    static func patchFiles(_ patch: String) -> [(verb: String, path: String)] {
        var files: [(String, String)] = []
        for line in patch.split(whereSeparator: \.isNewline) {
            for (mark, verb) in [("*** Update File: ", "Editing"), ("*** Add File: ", "Creating"), ("*** Delete File: ", "Deleting")]
            where line.hasPrefix(mark) {
                let path = line.dropFirst(mark.count).trimmingCharacters(in: .whitespaces)
                if !path.isEmpty, !files.contains(where: { $0.1 == path }) { files.append((verb, path)) }
            }
        }
        return files
    }

    /// Calls that are bookkeeping, not work: the phrase that shows stays.
    static func keepsPhrase(_ payload: [String: Any]) -> Bool {
        ["update_plan", "write_stdin"].contains(payload["name"] as? String ?? "")
    }

    /// What a call in the session file is doing; nil when it doesn't say (the row then says "Working").
    static func activity(_ payload: [String: Any]) -> LiveText? {
        let type = payload["type"] as? String ?? ""
        let name = payload["name"] as? String ?? ""
        switch type {
        case "local_shell_call":
            let action = payload["action"] as? [String: Any]
            return command(from: action?["command"]).map { CommandPhrase.activity($0) }
        case "custom_tool_call" where name == "apply_patch":
            let files = patchFiles(payload["input"] as? String ?? "")
            if files.count == 1 { return .doing(files[0].verb, LiveWording.fileName(files[0].path), file: true) }
            return files.isEmpty ? .doing("Editing files") : .doing("Editing", "\(files.count) files")
        case "web_search_call":
            let action = payload["action"] as? [String: Any]
            if action?["type"] as? String == "open_page" {
                return (action?["url"] as? String).flatMap(CommandPhrase.host).map { .doing("Reading", $0) } ?? .doing("Reading a page")
            }
            return .doing("Searching the web")
        case "function_call":
            if let server = payload["namespace"] as? String, !server.isEmpty {
                return .doing("Using", LiveWording.serverName(server.hasPrefix("mcp__") ? String(server.dropFirst(5)) : server))
            }
            if let (server, _) = LiveWording.mcp(name) { return .doing("Using", server) }
            let args = (payload["arguments"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
            switch name {
            case "exec_command", "shell_command", "shell", "container.exec":
                return command(from: args?["cmd"] ?? args?["command"]).map { CommandPhrase.activity($0) }
            case "spawn_agent": return .doing("Running an agent")
            case "view_image": return .doing("Looking at an image")
            default: return nil
            }
        default:
            return nil
        }
    }

    /// A command given as a string or as its words (["bash", "-lc", "cargo test"]).
    private static func command(from value: Any?) -> String? {
        if let s = value as? String { return s }
        guard let words = value as? [String], !words.isEmpty else { return nil }
        return words.map { $0.contains(where: \.isWhitespace) ? "'" + $0.replacingOccurrences(of: "'", with: "") + "'" : $0 }
            .joined(separator: " ")
    }
}

/// A Codex approval: Codex's PermissionRequest hook said it is about to ask. Whether the session needs you
/// is then decided from its session file: only while that turn runs, its approvals go to the user, and
/// the call it asks about has had no output for `delay` (an approval answered at once never shows).
struct CodexRequest: Equatable {
    var at: Date
    var ask: LiveText
    /// The call it asks about, once known (by the hook's tool_use_id, or the open call it came with).
    var callId: String?
}

enum CodexApproval {
    /// The same as Claude Code's: a prompt answered within this long is never shown.
    static let delay: TimeInterval = 6

    enum Verdict: Equatable {
        /// It waits for you.
        case waiting
        /// Too early to say (or the file has not been read since): ask again later.
        case notYet
        /// Answered, ended, or not the user's to answer: forget the request.
        case over
    }

    /// How a request stands against the turn in the session file. Links the request to its call on the way.
    static func judge(_ request: inout CodexRequest, turn: CodexTurn?, now: Date) -> Verdict {
        guard let turn else { return now.timeIntervalSince(request.at) > 60 ? .over : .notYet }
        if !turn.running {
            // The turn ended after the request (or so long ago that this file was read before the turn
            // began, and the request is stale by now).
            return turn.date >= request.at.addingTimeInterval(-1) || now.timeIntervalSince(request.at) > 60 ? .over : .notYet
        }
        if !turn.reviewedByUser { return .over }
        if now.timeIntervalSince(request.at) < delay { return .notYet }
        if request.callId == nil {
            // The call is written before Codex asks: the newest call open when the request came.
            request.callId = turn.openCalls.last { $0.at <= request.at.addingTimeInterval(2) }?.id
        }
        guard let id = request.callId else { return .over }
        return turn.openCalls.contains { $0.id == id } ? .waiting : .over
    }
}

import Foundation

/// The words of the live line: what a session asks you ("Allow Bash: npm test?") or what it is doing
/// ("Editing RateLimiter.swift"), made from a hook's tool name and the few fields of its input that
/// `ToolInput` reads. The view only lays them out.
///
/// Never shown: file contents, edits, patches, prompts, plans, typed text, search patterns and queries,
/// tool results, URLs (only their host). Each text is cut at a word boundary to its cap and marked as cut;
/// the view draws the one "…".
enum LiveWording {
    /// The most characters an ask has (with its lead, without its "?"), a question, an MCP server's
    /// question, an agent's description, and a command's short form.
    static let askCap = 48
    static let questionCap = 60
    static let elicitationCap = 50
    static let descriptionCap = 40

    // MARK: - Cleaning and cutting

    /// The first line, without control characters or terminal colour codes, its spaces run together.
    static func clean(_ raw: String) -> String {
        let first = raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let noColour = first.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
        let printable = String(noColour.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || $0 == "\t" }
            .map(Character.init))
        return printable.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The text cut to at most `max` characters, at the last space within them (no "…": the view adds it).
    static func cap(_ text: String, _ max: Int) -> (text: String, cut: Bool) {
        guard text.count > max else { return (text, false) }
        let head = text.prefix(max)
        let endsAWord = text.dropFirst(max).first == " "
        let atWord = endsAWord ? head : head.lastIndex(of: " ").map { head[..<$0] } ?? head
        let kept = (atWord.isEmpty ? head : atWord).trimmingCharacters(in: .whitespaces)
        return (kept, true)
    }

    /// Names that say little alone: shown with their folder.
    private static let generic: Set<String> = ["index.ts", "index.js", "index.tsx", "index.html", "README.md", "mod.rs",
                                               "__init__.py", "package.json", "main.rs", "lib.rs", "Cargo.toml"]

    /// A file as the live line names it: its name, with its folder for a name that says little alone
    /// (`api/index.ts`), never a home folder (`/Users/<name>`).
    static func fileName(_ path: String, withParent: Bool = false) -> String {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        let url = URL(fileURLWithPath: trimmed)
        let name = url.lastPathComponent
        guard withParent || generic.contains(name) else { return name }
        let parentURL = url.deletingLastPathComponent()
        let parent = parentURL.lastPathComponent
        let grand = parentURL.deletingLastPathComponent().path
        if parent.isEmpty || parent == "/" || parent == "." || parent == "~" || grand == "/Users" || grand == "/home" {
            return name
        }
        return parent + "/" + name
    }

    /// A word of a command without the user's home folder: `/Users/you/code/x` → `~/code/x`.
    static func withoutHome(_ w: String) -> String {
        w.replacingOccurrences(of: "/(Users|home)/[^/ ]+", with: "~", options: .regularExpression)
    }

    // MARK: - Names of tools and servers

    /// "create_issue" → "create issue", "listPullRequests" → "list pull requests".
    static func words(_ name: String) -> String {
        var out = ""
        var previous: Character?
        for c in name {
            if c == "_" || c == "-" {
                out.append(" ")
            } else {
                if c.isUppercase, let p = previous, p.isLowercase || p.isNumber { out.append(" ") }
                out.append(c)
            }
            previous = c
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    private static let knownServers: [String: String] = [
        "github": "GitHub", "gitlab": "GitLab", "linear": "Linear", "slack": "Slack", "notion": "Notion",
        "figma": "Figma", "sentry": "Sentry", "jira": "Jira", "gmail": "Gmail", "google drive": "Google Drive",
        "playwright": "Playwright", "context7": "Context7", "supabase": "Supabase", "stripe": "Stripe",
    ]

    /// An MCP server's name as people say it: "github" → "GitHub", "my_server" → "My Server".
    static func serverName(_ raw: String) -> String {
        let spaced = words(raw)
        if let known = knownServers[spaced.lowercased()] { return known }
        return spaced.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// "mcp__github__create_issue" → ("GitHub", "create issue").
    static func mcp(_ tool: String) -> (server: String, tool: String)? {
        guard tool.hasPrefix("mcp__") else { return nil }
        let parts = tool.dropFirst(5).components(separatedBy: "__")
        guard let server = parts.first, !server.isEmpty else { return nil }
        let name = parts.dropFirst().joined(separator: " ")
        return (serverName(server), words(name).lowercased())
    }

    /// A tool name in words, for what is not named better: "NotebookRead" → "Notebook Read".
    static func toolWords(_ tool: String) -> String {
        words(tool).split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    // MARK: - Claude Code: asks

    /// What a tool call that waits for your permission asks, from its PreToolUse (or PermissionRequest).
    static func ask(tool: String, input: ToolInput?) -> LiveText {
        let input = input ?? ToolInput()
        func object(_ lead: String, _ raw: String, middle: Bool = false) -> LiveText {
            let room = askCap - "Allow \(lead): ".count
            let (text, cut) = cap(raw, max(room, 8))
            return text.isEmpty ? .allow(lead) : .allow(lead, text, cut: cut, middle: middle && !cut)
        }
        switch tool {
        case "Bash", "PowerShell":
            guard let command = input.command else { return .allow(tool) }
            return object(tool, CommandPhrase.forAsk(command))
        case "Edit", "MultiEdit", "NotebookEdit", "Write":
            guard let path = input.filePath ?? input.notebookPath else { return .allow(tool == "Write" ? "Write" : "Edit") }
            return object(tool == "Write" ? "Write" : "Edit", fileName(path), middle: true)
        case "Read":
            guard let path = input.filePath else { return .allow("Read") }
            return object("Read", fileName(path, withParent: true), middle: true)
        case "WebFetch":
            guard let host = input.url.flatMap(CommandPhrase.host) else { return .allow("WebFetch") }
            return object("WebFetch", host)
        case "WebSearch":
            return .asking("Allow web search?")
        case "Agent", "Task":
            guard let d = input.description.map(clean), !d.isEmpty else { return .allow("agent") }
            return object("agent", d)
        case "Skill":
            guard let skill = input.skill.map(clean), !skill.isEmpty, skill.count <= 30 else { return .allow("Skill") }
            return .asking("Allow the \(skill) skill?")
        case "AskUserQuestion":
            return question(input)
        case "ExitPlanMode":
            return .asking("Approve the plan?")
        default:
            if let (server, name) = mcp(tool) {
                return name.isEmpty ? .allow(server) : object(server, name)
            }
            return .allow(tool)
        }
    }

    /// AskUserQuestion: the first question in its own words (cut at 60), "(+N more)" when it asks several.
    static func question(_ input: ToolInput) -> LiveText {
        guard let raw = input.firstQuestion.map(clean), !raw.isEmpty else { return .asking("Has a question") }
        var text = raw
        let asks = text.hasSuffix("?")
        if asks { text.removeLast() }
        let (kept, cut) = cap(text.trimmingCharacters(in: .whitespaces), questionCap)
        let more = input.questionCount > 1 ? " (+\(input.questionCount - 1) more)" : ""
        return .question(kept, suffix: (asks || cut ? "?" : "") + more, cut: cut)
    }

    /// What a Notification of Claude Code says when nothing pending names the ask: "Claude needs your
    /// permission to use Bash" → "Allow Bash?". Nil for a message that asks nothing ("waiting for your input").
    static func ask(fromMessage message: String?) -> LiveText? {
        guard let message, let range = message.range(of: #"permission to use [A-Za-z0-9_\-]+"#, options: .regularExpression) else {
            return nil
        }
        let tool = String(message[range].dropFirst("permission to use ".count))
        if let (server, _) = mcp(tool) { return .allow(server) }
        return .allow(tool)
    }

    /// The tool a Notification's message names, if any.
    static func tool(inMessage message: String?) -> String? {
        guard let message, let range = message.range(of: #"permission to use [A-Za-z0-9_\-]+"#, options: .regularExpression) else {
            return nil
        }
        return String(message[range].dropFirst("permission to use ".count))
    }

    /// An MCP server's question (Notification "elicitation_dialog"): "<server> asks: <message>".
    static func elicitation(server: String?, message: String?, url: Bool) -> LiveText {
        let name = server.map(serverName).flatMap { $0.isEmpty ? nil : $0 }
        if url { return .asking("\(name ?? "A tool") wants you to open a link") }
        let text = clean(message ?? "")
        guard !text.isEmpty else { return .asking("\(name ?? "A tool") has a question") }
        let (kept, cut) = cap(text, elicitationCap)
        guard let name else { return .question(kept, suffix: "", cut: cut) }
        return LiveText(kind: .question, lead: "\(name) asks:", object: kept, cut: cut, gist: "\(name) asks")
    }

    // MARK: - Claude Code: activity

    /// Tools that are bookkeeping, not work: they keep the phrase that was showing.
    static func keepsPhrase(_ tool: String) -> Bool {
        ["TodoWrite", "TodoRead", "ToolSearch", "SendMessage", "AskUserQuestion"].contains(tool)
            || ["Task", "Cron", "List"].contains { tool.hasPrefix($0) && tool != "Task" }
    }

    /// What a working session is doing, from a PreToolUse. Nil: keep the phrase that shows.
    /// `alike`: how many calls of this same tool are pending (with this one): "Reading 3 files".
    static func activity(tool: String, input: ToolInput?, alike: Int = 1) -> LiveText? {
        let input = input ?? ToolInput()
        if keepsPhrase(tool) { return nil }
        switch tool {
        case "Edit", "MultiEdit", "NotebookEdit":
            return (input.filePath ?? input.notebookPath).map { .doing("Editing", fileName($0), file: true) } ?? .doing("Editing files")
        case "Write":
            return input.filePath.map { .doing("Writing", fileName($0), file: true) } ?? .doing("Writing a file")
        case "Read":
            if alike > 1 { return .doing("Reading", "\(alike) files") }
            return input.filePath.map { .doing("Reading", fileName($0), file: true) } ?? .doing("Reading a file")
        case "Grep", "Glob", "LS": return .doing("Searching the code")
        case "WebSearch": return .doing("Searching the web")
        case "WebFetch": return input.url.flatMap(CommandPhrase.host).map { .doing("Reading", $0) } ?? .doing("Reading a page")
        case "Agent", "Task":
            if alike > 1 { return .doing("Running", "\(alike) agents") }
            guard let d = input.description.map(clean), !d.isEmpty else { return .doing("Running an agent") }
            let (kept, cut) = cap(d, descriptionCap)
            return .doing("Agent:", kept, cut: cut)
        case "Skill":
            guard let skill = input.skill.map(clean), !skill.isEmpty, skill.count <= 30 else { return .doing("Using a skill") }
            return .doing("Using the \(skill) skill")
        case "EnterPlanMode", "ExitPlanMode": return .doing("Planning")
        case "Bash", "PowerShell":
            guard let command = input.command else { return .doing("Running a command") }
            return CommandPhrase.activity(command, background: input.runInBackground)
        case "Monitor":
            guard let command = input.command else { return .doing("Watching") }
            return CommandPhrase.activity(command, watching: true)
        default:
            if let (server, _) = mcp(tool) { return .doing("Using", server) }
            let name = toolWords(tool)
            return name.isEmpty ? nil : .doing("Using", name)
        }
    }
}

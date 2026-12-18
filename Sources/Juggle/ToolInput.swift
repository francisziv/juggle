import Foundation

/// The few fields of a hook's `tool_input` that the live line names (Claude Code's tools, and Codex's
/// approvals). Nothing else is read: not a file's content, an edit, a prompt, a pattern or typed text.
/// Every field is read on its own and may be missing or of another shape (an MCP tool's arguments can be
/// anything): then it is simply not there, and the event still counts.
struct ToolInput: Decodable, Hashable {
    /// A shell command (Bash, PowerShell, Codex). Codex's apply_patch puts its patch here: only its
    /// "*** Update File:" lines are read.
    var command: String?
    var filePath: String?
    var notebookPath: String?
    var path: String?
    var url: String?
    /// An agent's short description (Agent, Task), or Codex's reason for a command ("network-access …").
    var description: String?
    /// The Skill tool's skill.
    var skill: String?
    /// AskUserQuestion: the first question, and how many there are.
    var firstQuestion: String?
    var questionCount = 0
    var runInBackground = false

    private enum Keys: String, CodingKey {
        case command, filePath, notebookPath, path, url, description, skill, questions, runInBackground
    }

    private struct Question: Decodable { var question: String? }
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: Keys.self) else { return }
        func text(_ key: Keys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        command = text(.command)
        if command == nil, let words = (try? c.decodeIfPresent([String].self, forKey: .command)) ?? nil {
            command = words.joined(separator: " ")
        }
        filePath = text(.filePath)
        notebookPath = text(.notebookPath)
        path = text(.path)
        url = text(.url)
        description = text(.description)
        skill = text(.skill)
        let questions = ((try? c.decodeIfPresent([Lenient<Question>].self, forKey: .questions)) ?? nil) ?? []
        questionCount = questions.count
        firstQuestion = questions.first?.value?.question
        runInBackground = ((try? c.decodeIfPresent(Bool.self, forKey: .runInBackground)) ?? nil) ?? false
    }
}

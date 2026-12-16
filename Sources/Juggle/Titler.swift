import Foundation

/// Writes a short "what is this session about" title with Claude (Haiku), through the
/// `claude` command line tool, so it uses whatever Claude Code account is signed in on this Mac.
final class Titler {
    private let queue = DispatchQueue(label: "Juggle.Titler", qos: .utility)
    private var inFlight = Set<String>()
    private lazy var claudePath: String? = Titler.findClaude()

    /// Asks for a title in the background; `done` runs on the main thread, only when a title came back.
    func requestTitle(sessionID: String, project: String, prompts: [String], done: @escaping (String) -> Void) {
        guard !inFlight.contains(sessionID), !prompts.isEmpty else { return }
        inFlight.insert(sessionID)
        let input = Titler.buildPrompt(project: project, prompts: prompts)

        queue.async { [weak self] in
            let title = self?.run(input: input)
            DispatchQueue.main.async {
                self?.inFlight.remove(sessionID)
                if let title, !title.isEmpty { done(title) }
            }
        }
    }

    static func buildPrompt(project: String, prompts: [String]) -> String {
        func clip(_ s: String) -> String {
            let one = s.replacingOccurrences(of: "\n", with: " ")
            return one.count > 300 ? String(one.prefix(300)) + "…" : one
        }
        var text = """
        Write a short title (2 to 5 words) for a Claude coding session.
        Describe what the session is working on overall: the project or task, not the latest message.
        Use the same language as the user's messages. Reply with the title only: no quotes, no period, nothing else.

        Project folder: \(project)
        First message: \(clip(prompts[0]))
        """
        let recent = prompts.dropFirst()
        if !recent.isEmpty {
            text += "\nRecent messages:\n" + recent.map { "- " + clip($0) }.joined(separator: "\n")
        }
        return text
    }

    private func run(input: String) -> String? {
        let process = Process()
        if let path = claudePath {
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["-p", "--model", "haiku", "--no-session-persistence"]
        } else {
            // Not found in the usual places: let the user's shell find it.
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lic", "claude -p --model haiku --no-session-persistence"]
        }

        var env = ProcessInfo.processInfo.environment
        // Apps opened from Finder get a minimal PATH; add the usual places for claude and node.
        let home = NSHomeDirectory()
        let extra = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        // Tells our own hook to ignore this run, so the title request never shows up as a session.
        env["JUGGLE_TITLER"] = "1"
        process.environment = env
        // Run outside any project, so no project files or settings are loaded.
        process.currentDirectoryURL = FileManager.default.temporaryDirectory

        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        do { try process.run() } catch {
            NSLog("Juggle: could not start claude for a title: \(error)")
            return nil
        }
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try? stdin.fileHandleForWriting.close()

        // Give up after 60 seconds; the first-line title stays.
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0 else { return nil }

        return Titler.clean(String(decoding: data, as: UTF8.self))
    }

    static func clean(_ raw: String) -> String {
        let line = raw
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        var t = line.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”`*#. "))
        if t.lowercased().hasPrefix("title:") { t = String(t.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
        return t.count > 42 ? String(t.prefix(41)) + "…" : t
    }

    private static func findClaude() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

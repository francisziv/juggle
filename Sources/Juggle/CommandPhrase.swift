import Foundation

/// Shell commands in a few words, for the live line: a command to allow ("find . -name *.o -mtime +30"),
/// or what a running one does ("Running npm test", "Reading Package.swift", "Searching the code").
/// Secrets are dropped on the way: values of NAME=value, headers, passwords and tokens, key-looking
/// strings, quoted strings, and everything of a URL but its host.
enum CommandPhrase {
    // MARK: - Reading a command

    struct Token: Equatable {
        enum Kind: Equatable { case word, op }
        var kind: Kind
        var text: String
        /// Some of it was in quotes (a message, a pattern, a script): never shown.
        var quoted = false
    }

    /// Splits a command line the way a shell would at its top level: words (quotes taken off, `$(…)` kept
    /// whole) and the operators between them (`&&`, `||`, `;`, `|`, `>`, `2>`, `<`, `&`, `<<`).
    static func tokens(_ line: String) -> [Token] {
        var out: [Token] = []
        var word = ""
        var quoted = false
        var inWord = false
        var chars = Array(line)[...]
        func flush() {
            if inWord { out.append(Token(kind: .word, text: word, quoted: quoted)) }
            word = ""
            quoted = false
            inWord = false
        }
        while let c = chars.first {
            chars = chars.dropFirst()
            switch c {
            case " ", "\t", "\n":
                flush()
            case "'", "\"":
                inWord = true
                quoted = true
                while let d = chars.first {
                    chars = chars.dropFirst()
                    if d == c { break }
                    if c == "\"", d == "\\", let e = chars.first { word.append(e); chars = chars.dropFirst(); continue }
                    word.append(d)
                }
            case "\\":
                inWord = true
                if let d = chars.first { word.append(d); chars = chars.dropFirst() }
            case "$" where chars.first == "(", "`":
                // A command inside the command: part of this word, whatever it holds.
                inWord = true
                word.append(c)
                let close: Character = c == "`" ? "`" : ")"
                var depth = 0
                while let d = chars.first {
                    chars = chars.dropFirst()
                    word.append(d)
                    if c == "$", d == "(" { depth += 1 } else if d == close {
                        if c == "`" { break }
                        depth -= 1
                        if depth == 0 { break }
                    }
                }
            case "&", "|", ";", ">", "<":
                // "2>" and "1>": a redirection, not a word "2".
                if c == ">", inWord, !quoted, word == "1" || word == "2" {
                    word = ""
                    inWord = false
                    out.append(Token(kind: .op, text: "2>"))
                    if chars.first == ">" { chars = chars.dropFirst() }
                    continue
                }
                flush()
                var op = String(c)
                if let d = chars.first, (c == "&" && (d == "&" || d == ">")) || (c == "|" && (d == "|" || d == "&"))
                    || (c == ">" && d == ">") || (c == "<" && d == "<") {
                    op.append(d)
                    chars = chars.dropFirst()
                    if op == "<<", chars.first == "<" { op.append("<"); chars = chars.dropFirst() }
                }
                out.append(Token(kind: .op, text: op))
            default:
                inWord = true
                word.append(c)
            }
        }
        flush()
        return out
    }

    // MARK: - Secrets

    /// Flags whose next word is a secret, for any program.
    private static let secretFlags: Set<String> = ["-H", "--header", "--password", "--token", "--key", "--user",
                                                   "--auth", "--cookie", "--secret", "--api-key"]
    /// Programs where "-u" and "-p" mean a user and a password (elsewhere they mean other things:
    /// `git push -u`, `mkdir -p`). They mean the same after a `login` subcommand, whatever the program
    /// (`docker login`, `podman login`, `helm registry login`, `npm login`).
    private static let loginPrograms: Set<String> = ["curl", "wget", "http", "https", "mysql", "mysqldump", "mariadb",
                                                     "psql", "pg_dump", "redis-cli", "mongo", "mongosh", "sshpass"]
    private static let secretWords = ["token", "key", "secret", "pass", "auth", "cookie", "session"]
    private static let keyPrefixes = ["sk-", "ghp_", "gho_", "ghu_", "ghs_", "github_pat_", "xox", "AKIA", "eyJ", "glpat-"]

    /// A word that looks like a key or a token: shown as "•••".
    static func looksLikeKey(_ w: String) -> Bool {
        if keyPrefixes.contains(where: { w.hasPrefix($0) }) && w.count >= 10 { return true }
        guard w.count >= 24 else { return false }
        let hex = w.allSatisfy(\.isHexDigit)
        let base64 = w.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+/=_-".contains($0)) }
            && w.contains(where: \.isNumber) && w.contains(where: \.isLetter) && !w.contains("/")
        return hex || base64
    }

    /// "NAME=value", "--token=…", "password:…": a setting that may hold a secret.
    static func isSetting(_ w: String) -> Bool {
        guard let eq = w.firstIndex(of: "="), eq != w.startIndex else { return false }
        let name = w[..<eq].drop { $0 == "-" }
        return !name.isEmpty && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }
    }

    private static func namesSecret(_ w: String) -> Bool {
        let lower = w.lowercased()
        guard let sep = lower.firstIndex(where: { $0 == "=" || $0 == ":" }) else { return false }
        let name = lower[..<sep]
        return secretWords.contains { name.contains($0) }
    }

    static func isURL(_ w: String) -> Bool { w.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*://", options: .regularExpression) != nil }

    static func host(_ w: String) -> String? {
        guard let host = URLComponents(string: w)?.host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: - A command to allow

    /// The command as an ask names it: flags kept (`-rf` matters), quoted strings as "…", secrets dropped
    /// or hidden, URLs as their host, paths in the user's home without the user's name.
    static func forAsk(_ command: String) -> String {
        let line = hidingSubstitutions(LiveWording.clean(command))
        var words: [String] = []
        var skipNext = false
        var program = ""
        var loggingIn = false
        for t in tokens(line) {
            if t.kind == .op { words.append(t.text); program = ""; loggingIn = false; continue }
            if skipNext { skipNext = false; continue }
            let w = t.text
            if t.quoted { words.append("…"); continue }
            if !w.hasPrefix("-"), isSetting(w) { continue } // NAME=value, before the program or after it
            if program.isEmpty { program = (w as NSString).lastPathComponent } else if w == "login" { loggingIn = true }
            let login = loginPrograms.contains(program) || loggingIn
            if secretFlags.contains(w) || (login && (w == "-u" || w == "-p")) {
                words.append(w)
                skipNext = true
                continue
            }
            // A secret stuck to its flag: -psecret, -uyou:pw, -HAuthorization:…
            if w.count > 2, !w.hasPrefix("--"), let flag = Optional(String(w.prefix(2))),
               flag == "-H" || (login && (flag == "-u" || flag == "-p")) {
                words.append(flag)
                continue
            }
            if namesSecret(w) || (w.hasPrefix("-") && isSetting(w) && secretFlags.contains(String(w.prefix { $0 != "=" }))) {
                continue
            }
            if isURL(w) { words.append(host(w) ?? "…"); continue }
            if w.contains("://") { // --url=https://you:token@host/x
                let name = w.firstIndex(of: "=").map { String(w[...$0]) } ?? ""
                let value = name.isEmpty ? w : String(w.dropFirst(name.count))
                words.append(name + (isURL(value) ? host(value) ?? "…" : "…"))
                continue
            }
            if looksLikeKey(w) { words.append("•••"); continue }
            words.append(LiveWording.withoutHome(w))
        }
        return words.joined(separator: " ")
    }

    /// The command with what runs inside it (`$(…)`, `` `…` ``, `<(…)`) shown as "…": its words are a
    /// command of their own, with secrets of their own.
    static func hidingSubstitutions(_ line: String) -> String {
        var out = ""
        var chars = Array(line)[...]
        while let c = chars.popFirst() {
            if c == "`" {
                out += "`…`"
                if let end = chars.firstIndex(of: "`") { chars = chars[(end + 1)...] } else { chars = [] }
            } else if "$<>".contains(c), chars.first == "(" {
                out += c == "$" ? "$(…)" : "…" // (a "<" would read as a redirection)
                var depth = 0
                while let d = chars.popFirst() {
                    if d == "(" { depth += 1 } else if d == ")" { depth -= 1; if depth == 0 { break } }
                }
            } else {
                out.append(c)
            }
        }
        return out
    }

    // MARK: - What a running command does

    private static let skippedSegments: Set<String> = ["cd", "pushd", "popd", "export", "source", ".", "set", "unset"]
    private static let wrappers: Set<String> = ["sudo", "env", "time", "nice", "nohup", "xcrun", "exec", "command"]
    private static let shells: Set<String> = ["bash", "sh", "zsh"]
    private static let interpreters: Set<String> = ["bash", "sh", "zsh", "python", "python3", "node", "ruby", "swift", "perl", "deno", "bun"]
    private static let cut: Set<String> = ["|", "|&", ">", ">>", "2>", "<", "&", "&>", "<<<"]

    /// The words of the command that runs: the first segment that does something (not `cd`, `export`, …),
    /// before any pipe or redirection, without NAME=value or wrappers (`sudo`, `timeout 60`, …); a
    /// `bash -c '…'` is looked into once.
    static func core(_ command: String, unwrap: Bool = true) -> [Token]? {
        var all = tokens(hidingSubstitutions(LiveWording.clean(command)))
        // A heredoc and what follows it is a script handed over: not a command to name.
        if let i = all.firstIndex(where: { $0.kind == .op && $0.text == "<<" }) { all = Array(all[..<i]) }
        var segments: [[Token]] = [[]]
        for t in all {
            if t.kind == .op, ["&&", "||", ";"].contains(t.text) { segments.append([]) } else { segments[segments.count - 1].append(t) }
        }
        for segment in segments {
            var words = Array(segment.prefix { !($0.kind == .op && cut.contains($0.text)) })
            while let first = words.first, first.kind == .word, !first.quoted {
                if isSetting(first.text) {
                    words.removeFirst()
                } else if wrappers.contains(first.text) {
                    words.removeFirst()
                    while let f = words.first, f.text.hasPrefix("-") || isSetting(f.text) { words.removeFirst() }
                } else if first.text == "timeout" {
                    words.removeFirst()
                    while let f = words.first, f.text.hasPrefix("-") { words.removeFirst() }
                    if !words.isEmpty { words.removeFirst() } // its time
                } else {
                    break
                }
            }
            guard let first = words.first, first.kind == .word else { continue }
            if skippedSegments.contains(first.text) { continue }
            if unwrap, shells.contains((first.text as NSString).lastPathComponent),
               let c = words.firstIndex(where: { $0.text == "-c" || $0.text == "-lc" || $0.text == "-ic" }), c + 1 < words.count {
                return core(words[c + 1].text, unwrap: false)
            }
            return words
        }
        return nil
    }

    /// The command in at most a few words: the program (or the script it runs) and up to two more words,
    /// with no flags, quotes, variables, settings, URLs or secrets, and paths as their last part.
    static func short(_ words: [Token]) -> String {
        guard let first = words.first else { return "" }
        var program = (first.text as NSString).lastPathComponent
        var rest = words.dropFirst()
        if interpreters.contains(program), let script = rest.first(where: { !$0.text.hasPrefix("-") }),
           !script.quoted, script.text.contains("/") || script.text.range(of: #"\.[a-z]{1,5}$"#, options: .regularExpression) != nil {
            program = (script.text as NSString).lastPathComponent
            rest = rest.drop { $0 != script }.dropFirst()
        }
        var parts = [program]
        var skipNext = false
        var loggingIn = false
        for t in rest where parts.count < 3 {
            let w = t.text
            if skipNext { skipNext = false; continue }
            if w == "login" { loggingIn = true }
            if secretFlags.contains(w) || ((loginPrograms.contains(program) || loggingIn) && (w == "-u" || w == "-p")) { skipNext = true }
            if t.kind == .op || t.quoted || w.isEmpty || w.hasPrefix("-") || w.hasPrefix("$") || w.contains("=")
                || isURL(w) || looksLikeKey(w) || namesSecret(w) || w.contains("`") || w == "…" { continue }
            parts.append(w.contains("/") ? (w as NSString).lastPathComponent : w)
        }
        var text = ""
        for p in parts {
            let next = text.isEmpty ? p : text + " " + p
            if next.count > 28 { break }
            text = next
        }
        return text.isEmpty ? String(program.prefix(28)) : text
    }

    private static let readers: Set<String> = ["cat", "head", "less", "more", "wc", "bat", "tail"]
    private static let searchers: Set<String> = ["rg", "grep", "egrep", "fgrep", "ag", "ack", "find", "fd"]
    private static let gitChecks: Set<String> = ["status", "diff", "log", "show", "blame"]
    private static let gitPhrases: [String: String] = [
        "add": "Committing", "commit": "Committing", "push": "Pushing", "pull": "Pulling", "fetch": "Pulling",
        "checkout": "Switching branch", "switch": "Switching branch", "rebase": "Rebasing", "merge": "Merging",
    ]

    /// What a running command is doing: "Running npm test", "Reading Package.swift", "Committing".
    static func activity(_ command: String, background: Bool = false, watching: Bool = false) -> LiveText {
        guard let words = core(command), let first = words.first,
              words.count > 1 || !LiveWording.clean(command).contains("<<") else { return .doing("Running a script") }
        let program = (first.text as NSString).lastPathComponent
        let args = words.dropFirst().filter { !$0.quoted && $0.kind == .word }.map(\.text)
        let operands = args.filter { !$0.hasPrefix("-") }
        let shortCommand = short(words)
        if watching { return .doing("Watching", shortCommand) }
        if background { return .doing("Starting", shortCommand) }
        func file(_ verb: String) -> LiveText {
            guard let f = operands.last(where: { !$0.hasPrefix("$") && !isURL($0) }) else { return .doing("Running", shortCommand) }
            return .doing(verb, LiveWording.fileName(f), file: true)
        }
        switch program {
        case "tail" where args.contains("-f") || args.contains("-F"): return file("Watching")
        case _ where readers.contains(program): return file("Reading")
        case "sed" where args.contains("-n"): return file("Reading")
        case _ where searchers.contains(program): return .doing("Searching the code")
        case "ls", "tree", "du": return .doing("Listing files")
        case "git":
            let sub = operands.first ?? ""
            if sub == "grep" { return .doing("Searching the code") }
            if gitChecks.contains(sub) { return .doing("Checking git") }
            if let phrase = gitPhrases[sub] { return .doing(phrase) }
            return .doing("Running", shortCommand)
        case "gh":
            return operands.prefix(2) == ["pr", "create"] ? .doing("Opening a pull request") : .doing("Checking GitHub")
        case "curl", "wget":
            if let h = args.lazy.filter(isURL).compactMap(host).first { return .doing("Fetching", h) }
            return .doing("Running", shortCommand)
        case "sleep": return .doing("Waiting")
        case "rm": return .doing("Removing files")
        case "mv": return .doing("Moving files")
        case "cp": return .doing("Copying files")
        default: return .doing("Running", shortCommand)
        }
    }
}

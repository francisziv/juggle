import Foundation

/// A JSON value that keeps its keys in the order they were written, read and written the way Python's `json`
/// module does it (`json.loads`, `json.dumps(…, indent=2)`). The hook installer (`HookInstaller`) edits the
/// user's Claude Code `settings.json` with it, so the file comes out exactly as `scripts/add_hooks.py` would
/// leave it: same order, same layout, same escapes. (`JSONSerialization` would sort or shuffle the keys and
/// escape every "/".)
indirect enum SettingsJSON: Equatable {
    case object([(key: String, value: SettingsJSON)])
    case array([SettingsJSON])
    case string(String)
    /// As written in the file (Python writes an integer back as it read it, and a fraction in its shortest form).
    case number(String)
    case bool(Bool)
    case null

    static func == (a: SettingsJSON, b: SettingsJSON) -> Bool {
        switch (a, b) {
        case let (.object(x), .object(y)):
            return x.count == y.count && zip(x, y).allSatisfy { $0.key == $1.key && $0.value == $1.value }
        case let (.array(x), .array(y)): return x == y
        case let (.string(x), .string(y)): return x == y
        case let (.number(x), .number(y)): return x == y
        case let (.bool(x), .bool(y)): return x == y
        case (.null, .null): return true
        default: return false
        }
    }

    // MARK: - Objects

    /// A key's value, if this is an object that has it.
    subscript(key: String) -> SettingsJSON? {
        guard case let .object(pairs) = self else { return nil }
        return pairs.first { $0.key == key }?.value
    }

    /// Sets a key's value in an object: in its place if the key is there, else at the end (as a Python dict does).
    mutating func set(_ key: String, _ value: SettingsJSON) {
        guard case var .object(pairs) = self else { return }
        if let i = pairs.firstIndex(where: { $0.key == key }) {
            pairs[i].value = value
        } else {
            pairs.append((key, value))
        }
        self = .object(pairs)
    }

    mutating func remove(_ key: String) {
        guard case var .object(pairs) = self else { return }
        pairs.removeAll { $0.key == key }
        self = .object(pairs)
    }

    var keys: [String] {
        guard case let .object(pairs) = self else { return [] }
        return pairs.map(\.key)
    }

    // MARK: - Reading

    struct Malformed: Error {}

    /// Reads JSON text as Python's `json.loads` does: a key given twice keeps its first place and its last value.
    static func parse(_ text: String) throws -> SettingsJSON {
        var reader = Reader(Array(text.unicodeScalars))
        reader.skipSpace()
        let value = try reader.value()
        reader.skipSpace()
        guard reader.atEnd else { throw Malformed() }
        return value
    }

    private struct Reader {
        let chars: [Unicode.Scalar]
        var i = 0
        var depth = 0

        init(_ chars: [Unicode.Scalar]) { self.chars = chars }

        var atEnd: Bool { i >= chars.count }
        var peek: Unicode.Scalar? { atEnd ? nil : chars[i] }

        mutating func skipSpace() {
            while let c = peek, c == " " || c == "\t" || c == "\n" || c == "\r" { i += 1 }
        }

        mutating func expect(_ word: String) throws {
            for c in word.unicodeScalars {
                guard peek == c else { throw Malformed() }
                i += 1
            }
        }

        mutating func value() throws -> SettingsJSON {
            guard let c = peek else { throw Malformed() }
            switch c {
            case "{": return try object()
            case "[": return try array()
            case "\"": return .string(try string())
            case "t": try expect("true"); return .bool(true)
            case "f": try expect("false"); return .bool(false)
            case "n": try expect("null"); return .null
            default: return .number(try number())
            }
        }

        mutating func nested<T>(_ read: (inout Reader) throws -> T) throws -> T {
            depth += 1
            guard depth < 512 else { throw Malformed() }
            defer { depth -= 1 }
            return try read(&self)
        }

        mutating func object() throws -> SettingsJSON {
            try nested { r in
                r.i += 1
                var result = SettingsJSON.object([])
                r.skipSpace()
                if r.peek == "}" { r.i += 1; return result }
                while true {
                    r.skipSpace()
                    guard r.peek == "\"" else { throw Malformed() }
                    let key = try r.string()
                    r.skipSpace()
                    try r.expect(":")
                    r.skipSpace()
                    result.set(key, try r.value())
                    r.skipSpace()
                    if r.peek == "," { r.i += 1; continue }
                    try r.expect("}")
                    return result
                }
            }
        }

        mutating func array() throws -> SettingsJSON {
            try nested { r in
                r.i += 1
                var items: [SettingsJSON] = []
                r.skipSpace()
                if r.peek == "]" { r.i += 1; return .array(items) }
                while true {
                    r.skipSpace()
                    items.append(try r.value())
                    r.skipSpace()
                    if r.peek == "," { r.i += 1; continue }
                    try r.expect("]")
                    return .array(items)
                }
            }
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= chars.count, let n = UInt32(String(String.UnicodeScalarView(chars[i..<i + 4])), radix: 16) else {
                throw Malformed()
            }
            i += 4
            return n
        }

        mutating func string() throws -> String {
            i += 1
            var out = String.UnicodeScalarView()
            while true {
                guard let c = peek else { throw Malformed() }
                i += 1
                switch c {
                case "\"":
                    return String(out)
                case "\\":
                    guard let e = peek else { throw Malformed() }
                    i += 1
                    switch e {
                    case "\"", "\\", "/": out.append(e)
                    case "b": out.append("\u{08}")
                    case "f": out.append("\u{0C}")
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    case "u":
                        var code = try hex4()
                        // A surrogate pair is one character; a lone half is kept as Python keeps it (here: U+FFFD).
                        if (0xD800..<0xDC00).contains(code), peek == "\\", i + 1 < chars.count, chars[i + 1] == "u" {
                            let save = i
                            i += 2
                            let low = try hex4()
                            if (0xDC00..<0xE000).contains(low) {
                                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                            } else {
                                i = save
                            }
                        }
                        out.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                    default:
                        throw Malformed()
                    }
                default:
                    // (Python's strict reading: no raw control characters inside a string.)
                    guard c.value >= 0x20 else { throw Malformed() }
                    out.append(c)
                }
            }
        }

        mutating func number() throws -> String {
            let start = i
            if peek == "-" { i += 1 }
            guard let first = peek, ("0"..."9").contains(first) else { throw Malformed() }
            if first == "0" {
                i += 1
            } else {
                while let c = peek, ("0"..."9").contains(c) { i += 1 }
            }
            var integer = true
            if peek == "." {
                integer = false
                i += 1
                guard let c = peek, ("0"..."9").contains(c) else { throw Malformed() }
                while let c = peek, ("0"..."9").contains(c) { i += 1 }
            }
            if peek == "e" || peek == "E" {
                integer = false
                i += 1
                if peek == "+" || peek == "-" { i += 1 }
                guard let c = peek, ("0"..."9").contains(c) else { throw Malformed() }
                while let c = peek, ("0"..."9").contains(c) { i += 1 }
            }
            let text = String(String.UnicodeScalarView(chars[start..<i]))
            if integer {
                // Python reads an integer as an int and writes it back the same ("-0" comes back as "0").
                return text == "-0" ? "0" : text
            }
            // A fraction comes back in Python's shortest form (1.50 → 1.5, 1E2 → 100.0).
            guard let d = Double(text), d.isFinite else { throw Malformed() }
            return d.description
        }
    }

    // MARK: - Writing

    /// The text Python's `json.dumps(value, indent=2)` gives (ASCII only, as Python escapes the rest).
    func pythonText(indent: Int = 2) -> String {
        var out = ""
        write(into: &out, level: 0, indent: indent)
        return out
    }

    private func write(into out: inout String, level: Int, indent: Int) {
        let inner = String(repeating: " ", count: (level + 1) * indent)
        let outer = String(repeating: " ", count: level * indent)
        switch self {
        case let .object(pairs):
            guard !pairs.isEmpty else { out += "{}"; return }
            out += "{\n"
            for (n, pair) in pairs.enumerated() {
                out += inner + Self.quoted(pair.key) + ": "
                pair.value.write(into: &out, level: level + 1, indent: indent)
                out += n == pairs.count - 1 ? "\n" : ",\n"
            }
            out += outer + "}"
        case let .array(items):
            guard !items.isEmpty else { out += "[]"; return }
            out += "[\n"
            for (n, item) in items.enumerated() {
                out += inner
                item.write(into: &out, level: level + 1, indent: indent)
                out += n == items.count - 1 ? "\n" : ",\n"
            }
            out += outer + "]"
        case let .string(s): out += Self.quoted(s)
        case let .number(n): out += n
        case let .bool(b): out += b ? "true" : "false"
        case .null: out += "null"
        }
    }

    /// A string as Python writes it with `ensure_ascii`: printable ASCII as it is, the rest escaped.
    static func quoted(_ s: String) -> String {
        var out = "\""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if c.value >= 0x20 && c.value < 0x7F {
                    out.unicodeScalars.append(c)
                } else if c.value > 0xFFFF {
                    let v = c.value - 0x10000
                    out += hex(0xD800 + (v >> 10)) + hex(0xDC00 + (v & 0x3FF))
                } else {
                    out += hex(c.value)
                }
            }
        }
        return out + "\""
    }

    private static func hex(_ v: UInt32) -> String {
        let digits = String(v, radix: 16)
        return "\\u" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }
}

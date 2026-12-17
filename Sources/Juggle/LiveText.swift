import Foundation

/// What a session is asking you or doing right now, in a few words, as the store hands it to the views:
/// "Allow Bash: npm test?", "Editing RateLimiter.swift". It takes the place of the status word on the
/// session's second line (the "live line").
///
/// Already sanitised and capped (see `LiveWording`); never the raw payload. Kept in memory only: it is
/// not saved with the list, not searched, and not logged.
struct LiveText: Equatable {
    enum Kind: Equatable {
        /// Something the session waits for you to allow: violet, the whole ask.
        case ask
        /// A question in the session's own words (or a stand-in for one): violet.
        case question
        /// What a working session is doing: the lead in Claude's orange, the object grey.
        case activity
    }

    var kind: Kind
    /// The verb phrase: "Allow Bash:", "Editing", "Agent:". May be the whole text ("Searching the code").
    var lead: String
    /// What it acts on, without its leading space: "npm test", "RateLimiter.swift". May be empty.
    var object: String = ""
    /// What must survive any cut: the ask's "?" (or "? (+2 more)").
    var suffix: String = ""
    /// A file name: cut in the middle so its extension stays.
    var middle = false
    /// The store cut the object at its cap (at a word boundary, with no "…"): the view draws the "…".
    var cut = false
    /// Its shortest form, for where nothing else fits: "Allow Bash?", "Has a question", "Agent".
    var gist: String

    var isAsk: Bool { kind != .activity }

    /// The whole text as one string (tooltips, VoiceOver, tests).
    var text: String {
        let shownObject = cut ? (LiveText.endOfCut(object[...]) ?? "") : object
        let parts = [lead, shownObject].filter { !$0.isEmpty }.joined(separator: " ")
        return parts + suffix
    }

    /// The same, for VoiceOver: without the question mark that only marks an ask on screen.
    var spoken: String {
        var t = text
        if t.hasSuffix("?") { t.removeLast() }
        return t
    }

    /// The end of a cut: back to the last letter or digit, then "…" (nil when no letter or digit is left).
    /// So a cut never leaves "…" against "*", "-" or the "?".
    static func endOfCut(_ s: Substring) -> String? {
        var t = s
        while let c = t.last, !(c.isLetter || c.isNumber) { t.removeLast() }
        return t.isEmpty ? nil : String(t) + "…"
    }

    // MARK: - Makers

    /// "Allow <tool>: <object>?" (or "Allow <tool>?" with nothing to name).
    static func allow(_ tool: String, _ object: String = "", cut: Bool = false, middle: Bool = false) -> LiveText {
        if object.isEmpty { return LiveText(kind: .ask, lead: "Allow \(tool)?", gist: "Allow \(tool)?") }
        return LiveText(kind: .ask, lead: "Allow \(tool):", object: object, suffix: "?", middle: middle, cut: cut,
                        gist: "Allow \(tool)?")
    }

    /// A whole ask in one phrase: "Approve the plan?", "Waiting for your approval".
    static func asking(_ phrase: String) -> LiveText {
        LiveText(kind: .ask, lead: phrase, gist: phrase)
    }

    /// A question in its own words: violet, cut at its end, its "?" kept.
    static func question(_ text: String, suffix: String, cut: Bool) -> LiveText {
        LiveText(kind: .question, lead: "", object: text, suffix: suffix, cut: cut, gist: "Has a question")
    }

    /// "Editing RateLimiter.swift", "Running npm test", "Searching the code".
    static func doing(_ verb: String, _ object: String = "", file: Bool = false, cut: Bool = false) -> LiveText {
        LiveText(kind: .activity, lead: verb, object: object, middle: file, cut: cut,
                 gist: verb.hasSuffix(":") ? String(verb.dropLast()) : verb)
    }
}

/// A stored property of a `Codable` type that is never written to disk and starts empty when read back
/// (the synthesised coding calls the two overloads below for it, which skip it).
@propertyWrapper
struct MemoryOnly<Value: Equatable>: Equatable {
    var wrappedValue: Value?
    init(wrappedValue: Value? = nil) { self.wrappedValue = wrappedValue }
}

extension MemoryOnly: Codable {
    init(from decoder: Decoder) throws { wrappedValue = nil }
    func encode(to encoder: Encoder) throws {}
}

extension KeyedEncodingContainer {
    mutating func encode<Value>(_ value: MemoryOnly<Value>, forKey key: Key) throws {}
}

extension KeyedDecodingContainer {
    func decode<Value>(_ type: MemoryOnly<Value>.Type, forKey key: Key) throws -> MemoryOnly<Value> { MemoryOnly() }
}

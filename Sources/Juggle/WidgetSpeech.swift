import Foundation

/// What the round button says to VoiceOver (spec §6): `1 needs you: Allow Bash: npm test, 3 working, 2 changed
/// since you last looked`. The asks are the same sanitised words the rows show, for the sessions whose balls
/// rest (at most 3, in the list's order), never anything more.
enum WidgetSpeech {
    static func summary(sessions: [Session], working: Int, unseen: Int) -> String {
        var parts: [String] = []
        let waiting = sessions.filter { $0.status == .waiting }
        if !waiting.isEmpty {
            var part = "\(waiting.count) need\(waiting.count == 1 ? "s" : "") you"
            let asks = waiting.prefix(3).compactMap { $0.liveLine?.spoken }
            if !asks.isEmpty { part += ": " + asks.joined(separator: "; ") }
            parts.append(part)
        }
        if working > 0 { parts.append("\(working) working") }
        if unseen > 0 { parts.append("\(unseen) changed since you last looked") }
        return parts.isEmpty ? "Nothing new" : parts.joined(separator: ", ")
    }
}

import Foundation

/// How the keyboard moves through the open list: plain rules on plain data, so they can be tested
/// without a window. `ListKeyboard` applies them as the list changes.
enum KeyRules {
    enum Move {
        case up, down, first, last
    }

    /// The rows the keyboard moves over, top to bottom: every row the list shows. Group headers are not
    /// rows, and a folded group has none (a search unfolds every group).
    static func rows(in groups: [SessionGroup], folded: (String) -> Bool) -> [Session] {
        groups.flatMap { folded($0.label) ? [] : $0.sessions }
    }

    /// Where the selection starts: on the first row that needs you, else on the first row (pinned rows
    /// come first in the list, so they come first here too).
    static func start(_ rows: [Session]) -> String? {
        rows.first { $0.status == .waiting }?.id ?? rows.first?.id
    }

    /// One row up or down, or to the first or last. It stops at the ends: no wrapping round. With nothing
    /// selected (or the selection gone), any key starts at the first row.
    static func move(_ selected: String?, _ move: Move, in rows: [String]) -> String? {
        guard let first = rows.first, let last = rows.last else { return nil }
        guard let selected, let i = rows.firstIndex(of: selected) else { return first }
        switch move {
        case .up: return rows[max(i - 1, 0)]
        case .down: return rows[min(i + 1, rows.count - 1)]
        case .first: return first
        case .last: return last
        }
    }

    /// The selection follows its session when rows move. If that session left the list, the row now in
    /// its place takes it (the last row, if it was at the end).
    static func follow(_ selected: String?, from old: [String], to new: [String]) -> String? {
        guard let selected, !new.isEmpty else { return nil }
        if new.contains(selected) { return selected }
        let place = old.firstIndex(of: selected) ?? 0
        return new[min(place, new.count - 1)]
    }

    /// Which row to scroll into view after a move: one beyond the selection in the direction it went, so
    /// the next row peeks out, or the selection itself at the ends.
    static func peek(_ selected: String, after move: Move, in rows: [String]) -> String {
        guard let i = rows.firstIndex(of: selected) else { return selected }
        switch move {
        case .down: return i + 1 < rows.count ? rows[i + 1] : selected
        case .up: return i > 0 ? rows[i - 1] : selected
        case .first, .last: return selected
        }
    }
}

/// The order ⌃⌥N goes through the sessions that need you: the one waiting longest first. It remembers
/// where it last went, so each press goes on to the next, round and round, even when the one it went to
/// has since been answered.
enum NeedsYouOrder {
    /// A place in the order: when the session started to wait, then its id (two can start together).
    struct Mark: Comparable {
        let since: Date
        let id: String

        init(_ session: Session) {
            since = session.since
            id = session.id
        }

        static func < (a: Mark, b: Mark) -> Bool { a.since != b.since ? a.since < b.since : a.id < b.id }
    }

    /// Every session that needs you, longest waiting first. All of them: in folded groups too, and
    /// whatever the search box holds.
    static func order(_ sessions: [Session]) -> [Session] {
        sessions.filter { $0.status == .waiting }.sorted { Mark($0) < Mark($1) }
    }

    /// The session after `mark` in that order, going round to the first after the last. Nil when nothing
    /// needs you.
    static func next(after mark: Mark?, in sessions: [Session]) -> Session? {
        let waiting = order(sessions)
        guard let mark else { return waiting.first }
        return waiting.first { Mark($0) > mark } ?? waiting.first
    }
}

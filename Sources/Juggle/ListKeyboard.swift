import AppKit
import Combine
import SwiftUI

/// The list while it has the keyboard: which row is selected, and where ⌃⌥N went last. The list has
/// the keyboard while its window is key (⌃⌥J, or a click in the search box); only then is a selection
/// drawn. With the mouse alone the list looks as it always did.
final class ListKeyboard: ObservableObject {
    /// The list's window is key: the keys go to the list.
    @Published private(set) var active = false
    /// The selected row's session.
    @Published private(set) var selected: String?
    /// A row to scroll into view (a new value each time, so the same row can be asked for twice).
    @Published private(set) var reveal: Reveal?
    /// The pointer moved on a row while the list has the keyboard (a row it was already on says so too).
    static let pointerMoved = PassthroughSubject<String, Never>()

    struct Reveal: Equatable {
        let id: String
        let serial: Int
        /// After a key: moved as the rows do. When the selection starts: at once.
        let animated: Bool
    }

    /// Where ⌃⌥N last went.
    var lastNext: NeedsYouOrder.Mark?
    /// The widget was hidden, and is on screen only for this use of the keyboard: it goes again after.
    var shownForThisUse = false
    var hideAgain: DispatchWorkItem?
    /// The keys are caught here while the list's window is key (see `PanelController.watchKeys`).
    var monitor: Any?
    var observers: [NSObjectProtocol] = []

    private var rows: [String] = []
    private var query = ""
    private var serial = 0
    /// Where the pointer was when the keyboard last moved the selection (or the pointer did). A row
    /// coming under a pointer that has not moved since (the list scrolled, or rows moved) is not chosen.
    private var pointer: NSPoint?
    private var hoverWatch: [AnyCancellable] = []

    init() {
        hoverWatch = [
            RowHover.shared.$id.sink { [weak self] id in self?.pointerOn(id) },
            Self.pointerMoved.sink { [weak self] id in self?.pointerOn(id) },
        ]
    }

    /// The list took the keyboard: the selection starts on the first row that needs you.
    func begin(rows list: [Session], query text: String) {
        rows = list.map(\.id)
        query = text
        pointer = NSEvent.mouseLocation
        selected = KeyRules.start(list)
        if !active { active = true }
        if let selected { ask(selected, animated: false) }
    }

    /// The list gave the keyboard back.
    func end() {
        if active { active = false }
        if selected != nil { selected = nil }
    }

    /// The list changed. Typing puts the selection on the first result; otherwise it stays with its
    /// session wherever that went.
    func update(rows list: [Session], query text: String) {
        let ids = list.map(\.id)
        defer {
            rows = ids
            query = text
        }
        guard active else { return }
        let next: String?
        if text != query {
            next = ids.first
            if let next { ask(next, animated: false) }
        } else {
            next = KeyRules.follow(selected, from: rows, to: ids) ?? KeyRules.start(list)
        }
        if next != selected { selected = next }
    }

    /// ↑, ↓, ⌥↑ or ⌥↓. Nothing happens when nothing is listed.
    func move(_ move: KeyRules.Move) {
        guard active, let next = KeyRules.move(selected, move, in: rows) else { return }
        pointer = NSEvent.mouseLocation
        if next != selected { selected = next }
        ask(KeyRules.peek(next, after: move, in: rows), animated: true)
    }

    /// A pointer that really moved onto a row takes the selection there.
    private func pointerOn(_ id: String?) {
        guard active, let id, rows.contains(id) else { return }
        let here = NSEvent.mouseLocation
        guard here != pointer else { return }
        pointer = here
        if selected != id { selected = id }
    }

    private func ask(_ id: String, animated: Bool) {
        serial += 1
        reveal = Reveal(id: id, serial: serial, animated: animated)
    }
}

extension Theme {
    /// The plate of the row (and the search box) that has the keyboard: a step brighter than `raised`.
    static let selected = Color(hex: 0xB9A8FF).opacity(0.14)
    /// The white rim round the row that has the keyboard, lit from above. A little quieter on the solid
    /// panel than on glass. The only outlined thing in the list: an outline means "this has the keyboard".
    static var selectionRim: LinearGradient {
        let (top, bottom) = glassAvailable ? (0.55, 0.30) : (0.40, 0.22)
        return LinearGradient(colors: [.white.opacity(top), .white.opacity(bottom)], startPoint: .top, endPoint: .bottom)
    }
}

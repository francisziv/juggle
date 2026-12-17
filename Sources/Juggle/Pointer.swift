import AppKit
import SwiftUI

/// The mouse pointer over Juggle says what the thing under it does: a hand on what opens something, an
/// open hand on what moves Juggle (closed while it moves), the text beam on the search box, the menu
/// pointer while ⌃ is held over something a ⌃-click opens a menu on, and the Dock's "poof" once a pop-up
/// is swiped far enough to go away when let go.
///
/// macOS leaves the pointer to the app in front, and Juggle is never in front while you point at it (its
/// windows don't take the keyboard from what you work in). So it asks once to set the pointer from
/// behind, and sets it itself as the mouse moves.
enum Pointer {
    /// What the mouse is over: which area (see `pointer(_:menu:)`), its pointer, and whether a ⌃-click
    /// opens a menu there.
    private static var over: (area: UUID, cursor: NSCursor, menu: Bool)?
    /// Something is being dragged: its pointer stays, whatever the mouse passes over.
    private static var held: NSCursor?
    private static var watch: [Any] = []

    static func start() {
        let connection = cgsDefaultConnection()
        _ = cgsSetConnectionProperty(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        // ⌃ pressed or let go without the mouse moving.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { _ in modifiersChanged() }) {
            watch.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { modifiersChanged(); return $0 }) {
            watch.append(local)
        }
        // A drag whose view went away before it ended (a pop-up timed out, the widget was hidden) never says
        // it let go: the button coming up does, wherever the mouse is.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { _ in mouseUp() }) {
            watch.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp, handler: { mouseUp(); return $0 }) {
            watch.append(local)
        }
    }

    private static func mouseUp() {
        guard held != nil else { return }
        // (After the view's own end of the drag, if it had one.)
        DispatchQueue.main.async { if held != nil { letGo() } }
    }

    /// Whether the mouse is over one of Juggle's windows: away from them, the pointer is another app's.
    private static var mouseOverJuggle: Bool {
        let mouse = NSEvent.mouseLocation
        return NSApp.windows.contains { $0.isVisible && $0.frame.contains(mouse) }
    }

    static func entered(_ area: UUID, _ cursor: NSCursor, menu: Bool) {
        over = (area, cursor, menu)
        show()
    }

    static func left(_ area: UUID) {
        // (The area the mouse went on to may have said so first.)
        guard over?.area == area else { return }
        over = nil
        if held == nil, mouseOverJuggle { NSCursor.arrow.set() }
    }

    /// A drag begins, or its pointer changes while it goes on.
    static func hold(_ cursor: NSCursor) {
        held = cursor
        cursor.set()
    }

    static func letGo() {
        held = nil
        if over != nil { show() } else if mouseOverJuggle { NSCursor.arrow.set() }
    }

    private static func modifiersChanged() {
        guard over != nil, held == nil else { return }
        // (A view that went away under the mouse, as the list closed, never heard that it left.)
        guard mouseOverJuggle else {
            over = nil
            return
        }
        show()
    }

    /// The pointer as it should be now.
    private static var current: NSCursor {
        if let held { return held }
        guard let over else { return .arrow }
        return over.menu && NSEvent.modifierFlags.contains(.control) ? .contextualMenu : over.cursor
    }

    /// Sets it again (AppKit asked for the pointer to be set: see `HoverHostingView`).
    static func refresh() { current.set() }

    private static func show() {
        if held == nil, over == nil { return }
        current.set()
    }
}

// The window server's own switch for "this app may set the pointer while it is not in front".
@_silgen_name("_CGSDefaultConnection")
private func cgsDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func cgsSetConnectionProperty(_ connection: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

private struct PointerArea: ViewModifier {
    let cursor: NSCursor
    let menu: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                switch phase {
                case .active: Pointer.entered(id, cursor, menu: menu)
                case .ended: Pointer.left(id)
                }
            }
            // (A view taken away under a still mouse, as a row that closes, hears no "ended".)
            .onDisappear { Pointer.left(id) }
    }
}

extension View {
    /// The pointer over this view. `menu`: a ⌃-click opens a menu here, so holding ⌃ shows the menu pointer.
    /// (One area per spot: inside a row, its buttons take the row's pointer rather than one of their own.)
    func pointer(_ cursor: NSCursor, menu: Bool = false) -> some View {
        modifier(PointerArea(cursor: cursor, menu: menu))
    }
}

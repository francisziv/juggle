import XCTest
@testable import Juggle

/// The items both menus open and close with: their words, order, shortcuts and when they can be chosen.
final class MenuEntriesTests: XCTestCase {
    func testTheFirstItems() {
        let some = MenuEntries.top(waiting: 2, widgetShown: true)
        XCTAssertEqual(some.map(\.title), ["Open List", "Next Session That Needs You", "Hide Widget"])
        XCTAssertEqual(some.map(\.shortcut), ["\u{2303}\u{2325}J", "\u{2303}\u{2325}N", ""])
        XCTAssertEqual(some.map(\.enabled), [true, true, true])
        // Nothing waits: ⌃⌥N's item can't be chosen. A hidden widget: "Show Widget".
        let none = MenuEntries.top(waiting: 0, widgetShown: false)
        XCTAssertFalse(none[1].enabled)
        XCTAssertEqual(none[2].title, "Show Widget")
    }

    func testCheckForUpdatesSitsRightAboveQuit() {
        XCTAssertEqual(MenuEntries.end(updates: true).map(\.title), ["Set Up Juggle…", "Check for Updates…", "Quit Juggle"])
        XCTAssertEqual(MenuEntries.end(updates: false).map(\.title), ["Set Up Juggle…", "Quit Juggle"])
        XCTAssertEqual(MenuEntries.end(updates: true).last?.shortcut, "\u{2318}Q")
    }
}

import AppKit
import SwiftUI
import XCTest
@testable import Juggle

/// The two AppKit pieces the keyboard leans on, checked in windows that are never put on screen.
final class KeyboardWindowTests: XCTestCase {
    /// The quiet pill's window is sized from what the pill needs: wide enough for its words.
    @MainActor func testQuietPillHasItsSize() {
        let host = NSHostingView(rootView: QuietPill(text: "Nothing needs you"))
        host.sizingOptions = []
        let size = QuietNotice.measure(host)
        XCTAssertGreaterThan(size.width, 100)
        XCTAssertEqual(size.height, QuietPill.height, accuracy: 0.5)
    }

    /// ⌃⌥J puts the caret in the search box by finding its text field in the list's window.
    @MainActor func testTheSearchBoxHasATextFieldToFocus() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 60), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        let host = NSHostingView(rootView: SearchBox(query: .constant(""), keyboard: true).frame(width: 340))
        host.frame = window.contentRect(forFrameRect: window.frame)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        XCTAssertNotNil(PanelController.searchField(in: host))
    }
}

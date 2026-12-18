import AppKit
import XCTest
@testable import Juggle

/// The count on the menu bar icon: its text, its width, and its own 1× drawing.
final class MenuBadgeTests: XCTestCase {
    func testLabel() {
        XCTAssertNil(MenuBadge.label(0))
        XCTAssertEqual(MenuBadge.label(1), "1")
        XCTAssertEqual(MenuBadge.label(12), "12")
        XCTAssertEqual(MenuBadge.label(99), "99")
        XCTAssertEqual(MenuBadge.label(140), "99")
    }

    func testWidthNeverChangesWithTheScreen() {
        XCTAssertEqual(MenuBadge.width(0), 22)
        XCTAssertEqual(MenuBadge.width(3), 29)
        XCTAssertEqual(MenuBadge.width(12), 33)
        XCTAssertEqual(MenuBadge.width(500), 33)
        XCTAssertEqual(MenuBadge.icon(count: 0).size, NSSize(width: 22, height: 16))
        XCTAssertEqual(MenuBadge.icon(count: 7).size, NSSize(width: 29, height: 16))
        XCTAssertEqual(MenuBadge.icon(count: 42).size, NSSize(width: 33, height: 16))
        XCTAssertTrue(MenuBadge.icon(count: 7).isTemplate)
    }

    func testCapsuleIsClearOfTheKnot() {
        // The capsule starts at x = 17 and sits 0.5 pt above the bottom, 11 pt tall.
        XCTAssertEqual(MenuBadge.capsule("3"), NSRect(x: 17, y: 0.5, width: 11, height: 11))
        XCTAssertEqual(MenuBadge.capsule("12"), NSRect(x: 17, y: 0.5, width: 15, height: 11))
        // The knot, moved 2 pt left, leaves 1.1 pt between its stroke and the one-digit circle.
        let knot = MenuBadge.knot(centre: NSPoint(x: 9 - 0.83, y: 8 - 1.22))
        var clear = CGFloat.infinity
        var points = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<knot.elementCount {
            _ = knot.element(at: i, associatedPoints: &points)
            clear = min(clear, hypot(points[0].x - 22.5, points[0].y - 6) - 5.5 - knot.lineWidth / 2)
        }
        XCTAssertEqual(clear, 1.1, accuracy: 0.05)
    }

    func testAccessibilityLabel() {
        XCTAssertEqual(MenuBadge.accessibilityLabel(0), "Juggle")
        XCTAssertEqual(MenuBadge.accessibilityLabel(1), "Juggle, 1 session needs you")
        XCTAssertEqual(MenuBadge.accessibilityLabel(2), "Juggle, 2 sessions need you")
    }

    /// On Retina the number is knocked out of a filled capsule; at 1× there is no capsule, only the digits.
    func testItsOwn1xVersion() throws {
        let icon = MenuBadge.icon(count: 1)
        func alpha(scale: CGFloat, at point: NSPoint) throws -> CGFloat {
            let rep = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(icon.size.width * scale), pixelsHigh: Int(icon.size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = icon.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            icon.draw(in: NSRect(origin: .zero, size: icon.size))
            NSGraphicsContext.restoreGraphicsState()
            // (Bitmap rows count from the top.)
            let x = Int(point.x * scale), y = Int((icon.size.height - point.y) * scale)
            return try XCTUnwrap(rep.colorAt(x: x, y: y)).alphaComponent
        }
        // Inside the capsule, near its left edge and clear of the digit: filled on Retina, empty at 1×.
        let edge = NSPoint(x: 18.2, y: 6)
        XCTAssertGreaterThan(try alpha(scale: 2, at: edge), 0.9)
        XCTAssertLessThan(try alpha(scale: 1, at: edge), 0.1)
    }
}

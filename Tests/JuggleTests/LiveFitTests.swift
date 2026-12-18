import XCTest
@testable import Juggle

/// Cutting a live line to the room it has (spec §1.4): measured with the font the row draws it in.
final class LiveFitTests: XCTestCase {
    private let ask = LiveText.allow("Bash", "rm -rf build/ && npm run test -- --coverage")

    func testItFitsWholeWhenThereIsRoom() {
        XCTAssertEqual(LiveFit.object(ask, fitting: 1000), LiveFit.fullObject(ask))
    }

    func testATailCutEndsOnALetterAndKeepsItsQuestionMark() {
        for room in stride(from: 70, through: 260, by: 3) {
            guard let cut = LiveFit.object(ask, fitting: CGFloat(room)), cut != LiveFit.fullObject(ask) else { continue }
            XCTAssertTrue(cut.hasSuffix("…?"), cut)
            let before = cut.dropLast(2).last
            XCTAssertTrue(before?.isLetter == true || before?.isNumber == true, "\(room): \(cut)")
            XCTAssertLessThanOrEqual(LiveFit.leadWidth(ask) + LiveFit.width(" " + cut, weight: LiveFit.objectWeight(ask)),
                                     CGFloat(room))
        }
    }

    func testAMiddleCutKeepsTheFileExtension() {
        let edit = LiveText.doing("Editing", "PaymentReconciliationScheduler.swift", file: true)
        XCTAssertTrue(edit.middle)
        let cut = LiveFit.object(edit, fitting: 150)
        XCTAssertNotNil(cut)
        XCTAssertTrue(cut?.contains("…") == true, cut ?? "")
        XCTAssertTrue(cut?.hasSuffix(".swift") == true, cut ?? "")
        XCTAssertTrue(cut?.hasPrefix("Pay") == true, cut ?? "")
    }

    func testNoRoomForALetterGivesNothingSoTheGistShows() {
        XCTAssertNil(LiveFit.object(ask, fitting: LiveFit.leadWidth(ask) + 4))
        XCTAssertEqual(ask.gist, "Allow Bash?")
    }

    func testTheCardKeepsTheWholeAskOnlyWithTheTitleLeftItsRoom() {
        let short = LiveText.allow("Bash", "npm test")
        XCTAssertTrue(LiveFit.keepsWholeAsk(title: "Fix CI", live: short))
        XCTAssertTrue(LiveFit.keepsWholeAsk(title: "Migrate billing to Stripe webhooks", live: short))
        // A long ask leaves the title less than its floor: the card shows the gist.
        XCTAssertFalse(LiveFit.keepsWholeAsk(title: "Migrate billing to Stripe webhooks", live: ask))
        // A title shorter than the floor needs only its own width.
        let title = "CI"
        let room = LiveFit.width(" · ", weight: .regular) + LiveFit.width(ask) + LiveFit.width(title, weight: .regular)
        XCTAssertTrue(LiveFit.keepsWholeAsk(title: title, live: ask, width: room))
        XCTAssertFalse(LiveFit.keepsWholeAsk(title: title, live: ask, width: room - 2))
    }
}

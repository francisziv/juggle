import AppKit
import SwiftUI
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
            XCTAssertLessThanOrEqual(LiveFit.width(LiveFit.runs(ask, object: cut)), CGFloat(room))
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

/// The measure against SwiftUI itself, and the row's line as the list lays it out.
final class LiveLineLayoutTests: XCTestCase {
    private static func input(_ json: String) -> ToolInput {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return (try? decoder.decode(ToolInput.self, from: Data(json.utf8))) ?? ToolInput()
    }

    /// The made-up long ask of the long-text pictures (spec §1.3's example).
    private let longAsk = LiveWording.ask(tool: "Bash", input: input(#"{"command": "find . -name *.o -mtime +30 -exec rm {} \\;"}"#))
    private let rests = [" · 2m · CLI · you@work.com · monorepo-infrastructure", " · 2m · CLI · you@work.com", " · 2m"]

    /// The width SwiftUI lays a fitted line out in.
    @MainActor private func drawn(_ live: LiveText, _ layout: LiveSecondLine.Layout) -> CGFloat {
        let line = HStack(spacing: 0) {
            LiveTextView(live: live, object: layout.object, gistOnly: layout.gistOnly)
            Text(layout.rest).lineLimit(1).fixedSize()
        }
        .font(.system(size: LiveFit.size))
        .monospacedDigit()
        return NSHostingView(rootView: line).fittingSize.width
    }

    @MainActor func testTheMeasureIsNeverShortOfSwiftUIsAndNotFarOver() {
        let lives = [longAsk, .allow("Bash", "npm test"), .doing("Editing", "RateLimiter.swift", file: true),
                     LiveText.allow("Bash", "rm -rf build/ && npm run test -- --coverage"), CommandPhrase.activity("cargo bench")]
        for live in lives {
            for rest in rests {
                let layout = LiveSecondLine.Layout(object: nil, rest: rest)
                let real = drawn(live, layout)
                let measured = LiveFit.width(LiveFit.runs(live, rest: rest))
                XCTAssertGreaterThanOrEqual(measured, real, "\(live.text)\(rest)")
                XCTAssertLessThanOrEqual(measured - real, 4, "\(live.text)\(rest)")
            }
        }
    }

    func testALongAskIsCutToTheLastWholeLetterThatFits() {
        let layout = LiveSecondLine.layout(longAsk, rests: rests, width: Metrics.rowText)
        XCTAssertEqual(layout.rest, " · 2m")
        let object = layout.object ?? ""
        XCTAssertTrue(object.hasPrefix("find . -name *.o -mtime +30 -ex") && object.hasSuffix("…?"), object)
        // It ends near the column's end: the line fits, and one more letter would not.
        XCTAssertLessThanOrEqual(LiveFit.width(LiveFit.runs(longAsk, object: object, rest: layout.rest)), Metrics.rowText)
        let kept = object.dropLast(2)
        let full = LiveFit.fullObject(longAsk)
        let more = String(full.prefix(kept.count + 1)) + "…?"
        XCTAssertGreaterThan(LiveFit.width(LiveFit.runs(longAsk, object: more, rest: layout.rest)), Metrics.rowText)
    }

    /// The keyboard's selected row keeps its time in sight: the line is fitted to what the return glyph leaves.
    @MainActor func testTheSelectedRowKeepsItsTimeClearOfTheReturnGlyph() {
        XCTAssertEqual(SessionRow.textWidth(pinned: false, returnMark: true), 250)
        XCTAssertEqual(SessionRow.textWidth(pinned: true, returnMark: true), 250)
        XCTAssertEqual(SessionRow.textWidth(pinned: false, returnMark: false), Metrics.rowText)
        XCTAssertEqual(SessionRow.textWidth(pinned: true, returnMark: false), Metrics.pinnedRowText)
        let width = SessionRow.textWidth(pinned: false, returnMark: true)
        let layout = LiveSecondLine.layout(longAsk, rests: rests, width: width)
        XCTAssertEqual(layout.rest, " · 2m")
        XCTAssertNotNil(layout.object)
        XCTAssertLessThanOrEqual(drawn(longAsk, layout), width)
    }
}

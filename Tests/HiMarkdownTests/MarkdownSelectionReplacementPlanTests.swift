import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSelectionReplacementPlanTests: XCTestCase {
    func testBuildsReverseReplacementOrderAndFinalSelectionForMultipleSelections() throws {
        let plan = try XCTUnwrap(MarkdownSelectionReplacementPlan(
            ranges: [
                NSRange(location: 8, length: 7),
                NSRange(location: 20, length: 5)
            ],
            replacementLength: 5,
            sourceLength: 26
        ))

        XCTAssertEqual(plan.replacementRanges, [
            NSRange(location: 20, length: 5),
            NSRange(location: 8, length: 7)
        ])
        XCTAssertEqual(plan.sourceRanges, [
            NSRange(location: 8, length: 7),
            NSRange(location: 20, length: 5)
        ])
        XCTAssertEqual(plan.finalSelection, NSRange(location: 23, length: 0))
    }

    func testExtractsSelectedTextInSourceOrder() throws {
        let source = "Before **one** middle *two* after" as NSString
        let plan = try XCTUnwrap(MarkdownSelectionReplacementPlan(
            ranges: [
                source.range(of: "*two*"),
                source.range(of: "**one**")
            ],
            replacementLength: 0,
            sourceLength: source.length
        ))

        // Source order (not selection order), newline-separated so the disjoint
        // fragments stay distinct rather than running together.
        XCTAssertEqual(plan.selectedText(in: source), "**one**\n*two*")
    }

    func testCalculatesFinalSelectionForVariableLengthReplacements() throws {
        let plan = try XCTUnwrap(MarkdownSelectionReplacementPlan(
            ranges: [
                NSRange(location: 5, length: 4),
                NSRange(location: 14, length: 5)
            ],
            replacementLength: 0,
            sourceLength: 25
        ))

        XCTAssertEqual(
            plan.finalSelectionForVariableReplacements(lengthsInSourceOrder: [37, 38]),
            NSRange(location: 85, length: 0)
        )
    }

    func testKeepsInsertionPointsWhenReplacingMultipleCursors() throws {
        let plan = try XCTUnwrap(MarkdownSelectionReplacementPlan(
            ranges: [
                NSRange(location: 3, length: 0),
                NSRange(location: 8, length: 0)
            ],
            replacementLength: 2,
            sourceLength: 10
        ))

        XCTAssertEqual(plan.replacementRanges, [
            NSRange(location: 8, length: 0),
            NSRange(location: 3, length: 0)
        ])
        XCTAssertEqual(plan.finalSelection, NSRange(location: 12, length: 0))
    }

    func testRejectsOutOfBoundsRanges() {
        let plan = MarkdownSelectionReplacementPlan(
            ranges: [
                NSRange(location: 4, length: 4),
                NSRange(location: 12, length: 1)
            ],
            replacementLength: 3,
            sourceLength: 10
        )

        XCTAssertNil(plan)
    }

    func testRejectsNegativeLengthRanges() {
        let plan = MarkdownSelectionReplacementPlan(
            ranges: [
                NSRange(location: 4, length: -1)
            ],
            replacementLength: 3,
            sourceLength: 10
        )

        XCTAssertNil(plan)
    }

    func testRejectsOverlappingRanges() {
        let plan = MarkdownSelectionReplacementPlan(
            ranges: [
                NSRange(location: 4, length: 6),
                NSRange(location: 8, length: 5)
            ],
            replacementLength: 3,
            sourceLength: 20
        )

        XCTAssertNil(plan)
    }
}

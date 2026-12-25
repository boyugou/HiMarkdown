import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewContainerSourceEditTests: XCTestCase {
    @MainActor
    func testRecordsPendingReparseRangeForTextEdit() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 6, length: 10))
    }

    @MainActor
    func testInvalidPendingSourceEditFallsBackToFullDocumentReparse() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: -1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 22))
    }

    @MainActor
    func testCoalescesPendingReparseRangesAcrossMultipleTextEdits() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 2, length: 1))
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 18, length: 1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 22))
    }

    @MainActor
    func testPendingReparseRangeUsesLastRenderedBlockIndexForInFlightEdit() {
        let container = MarkdownTextViewContainer()
        container.updateText("| Name |\n| --- |\n| Old |\nAfter\n")
        container.textView.string = "| Name |\n| --- |\nOld edited\nAfter\n"

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 18, length: 3))

        // Window maps the table's pre-edit range into the +3-grown source (== full parse), not the un-mapped {0,28}.
        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 34))
    }

    @MainActor
    func testRenderingCachesSourceOrderedReparseBlocks() {
        let container = MarkdownTextViewContainer()
        container.updateText("Intro\n```swift\nlet value = 1\n```\n")

        let reparseBlocks = container.lastRenderedReparseBlocks ?? []

        XCTAssertFalse(reparseBlocks.isEmpty)
        XCTAssertTrue(MarkdownReparseWindowPlanner.blocksAreSourceOrdered(reparseBlocks))
        XCTAssertEqual(reparseBlocks.first?.sourceRange, NSRange(location: 0, length: 5))
    }

    @MainActor
    func testSourceCodeModePendingReparseRangeDoesNotExpandCurrentTable() {
        let container = MarkdownTextViewContainer()
        container.updateText("| Name |\n| --- |\n| Old |\nAfter\n")
        container.sourceCodeMode = true

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 20, length: 1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 17, length: 8))
    }

    @MainActor
    func testStructuredReplacementsApplyInSourceOrderRegardlessOfInputOrder() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)

        container.applyStructuredReplacements(
            [
                (range: (source as NSString).range(of: "Beta"), replacement: "B"),
                (range: (source as NSString).range(of: "Alpha"), replacement: "A")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, "A B Gamma")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 1, length: 0))
    }

    @MainActor
    func testDirectStructuredEditRecordsPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.apply(
            replacementString: "X",
            replacementRange: NSRange(location: 8, length: 1),
            selectedRangeAfterEdit: NSRange(location: 9, length: 0)
        )

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 6, length: 10))
    }

    @MainActor
    func testStructuredReplacementsRecordCoalescedPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        let rest = "\nWords that no replacement touches.\n"
        container.updateText("Alpha\nBeta text\nGamma\n" + rest)

        container.applyStructuredReplacements(
            [
                (range: NSRange(location: 8, length: 1), replacement: "X"),
                (range: NSRange(location: 18, length: 1), replacement: "Y"),
            ],
            selectedRangeAfterEdit: NSRange(location: 9, length: 0)
        )

        // Both replacements and the lines around them, to the blank line below.
        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 23))
    }

    @MainActor
    func testStructuredReplacementsIgnoreOverlappingRanges() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        container.applyStructuredReplacements(
            [
                (range: NSRange(location: 0, length: 8), replacement: "A"),
                (range: NSRange(location: 6, length: 4), replacement: "B")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testStructuredReplacementsIgnoreOutOfBoundsRanges() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: 5))

        container.applyStructuredReplacements(
            [
                (range: NSRange(location: 0, length: 5), replacement: "A"),
                (range: NSRange(location: 100, length: 1), replacement: "B")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 0, length: 5))
    }

    @MainActor
    func testStructuredReplacementsAreAtomicWhenAReplacementIsRejected() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))
        let denyingDelegate = MarkdownTextViewDenyingChangeDelegate(deniedRange: (source as NSString).range(of: "Beta"))
        container.textView.delegate = denyingDelegate

        container.applyStructuredReplacements(
            [
                (range: (source as NSString).range(of: "Alpha"), replacement: "A"),
                (range: (source as NSString).range(of: "Beta"), replacement: "B")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testDirectStructuredEditRejectsInvalidReplacementRange() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        container.apply(
            replacementString: "X",
            replacementRange: NSRange(location: -1, length: 0),
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testDirectStructuredEditRejectsInvalidSelectionAfterEdit() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        container.apply(
            replacementString: "B",
            replacementRange: NSRange(location: 6, length: 4),
            selectedRangeAfterEdit: NSRange(location: 100, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testRenderingConsumesPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertNil(container.pendingReparseRange)
    }

    @MainActor
    func testRenderingRecordsConsumedReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.lastConsumedReparseRange, NSRange(location: 6, length: 10))
    }

    @MainActor
    func testExternalTextUpdateClearsPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        container.updateText("Replacement")

        XCTAssertNil(container.pendingReparseRange)
    }

    @MainActor
    func testExternalTextUpdateClearsConsumedReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))
        container.applyMarkdownRendering(preservingSelection: true)

        container.updateText("Replacement")

        XCTAssertNil(container.lastConsumedReparseRange)
    }

    @MainActor
    func testReturnEditDoesNotApplyStructuredEditWithMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "- apple\n- "
        let selections = [
            NSValue(range: NSRange(location: 10, length: 0)),
            NSValue(range: NSRange(location: 2, length: 0))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections
        let normalizedSelections = container.textView.selectedRanges

        XCTAssertFalse(container.applyReturnEdit(in: NSRange(location: 10, length: 0)))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, normalizedSelections)
    }

    @MainActor
    func testExternalTextUpdateKeepsTheSelectionWhereItIsInTheText() {
        let container = MarkdownTextViewContainer()
        container.updateText("A much longer document")
        container.textView.setSelectedRange(NSRange(location: 9, length: 12))

        container.updateText("Still a much longer document")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 15, length: 12))

        // Nothing of the old text is left, and the new one ends before the old place.
        container.updateText("12345")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }
}

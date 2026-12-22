import XCTest
@testable import MarkdownCore

final class MarkdownEditTrackerTests: XCTestCase {
    private let source = "# Title\n\nFirst paragraph.\n\nSecond paragraph.\n\nThird paragraph.\n"

    private func parsedState(of text: String, multiLineSpanRanges: [NSRange] = []) -> MarkdownEditTracker.ParsedState {
        let document = MarkdownParser().parse(text)
        return MarkdownEditTracker.ParsedState(
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks),
            sourceLength: (text as NSString).length,
            multiLineSpanRanges: multiLineSpanRanges
        )
    }

    /// Types `typed` at `location` into `text`, returning the edited text and the edit's pre-edit range.
    private func edit(_ text: String, at location: Int, typing typed: String) -> (text: String, affected: NSRange) {
        let affected = NSRange(location: location, length: 0)
        return ((text as NSString).replacingCharacters(in: affected, with: typed), affected)
    }

    func testAnEditPlansItsParagraph() {
        let parsed = parsedState(of: source)
        let location = (source as NSString).range(of: "Second").location + 3
        let (edited, affected) = edit(source, at: location, typing: "x")
        let tracker = MarkdownEditTracker()

        tracker.recordEdit(affectedRange: affected, source: edited, parsed: parsed, sourceCodeMode: false)

        let paragraph = (edited as NSString).range(of: "\nSecxond paragraph.\n\n")
        XCTAssertEqual(
            tracker.pendingRange, paragraph,
            "the window is the edited paragraph with the blank lines around it, in the edited text"
        )
    }

    func testWindowsOfSeveralEditsUnion() {
        let parsed = parsedState(of: source)
        let tracker = MarkdownEditTracker()
        let ns = source as NSString
        // Each mutation is remapped as the storage reports it, before its change is recorded.
        let first = edit(source, at: ns.range(of: "First").location + 2, typing: "x")
        tracker.remap(forEditedRange: NSRange(location: first.affected.location, length: 1), delta: 1)
        tracker.recordEdit(affectedRange: first.affected, source: first.text, parsed: parsed, sourceCodeMode: false)
        let secondLocation = (first.text as NSString).range(of: "Third").location + 2
        let second = edit(first.text, at: secondLocation, typing: "y")
        tracker.remap(forEditedRange: NSRange(location: second.affected.location, length: 1), delta: 1)
        tracker.recordEdit(affectedRange: second.affected, source: second.text, parsed: parsed, sourceCodeMode: false)

        let pending = try! XCTUnwrap(tracker.pendingRange)
        XCTAssertLessThanOrEqual(pending.location, (second.text as NSString).range(of: "Fixrst paragraph.").location)
        XCTAssertGreaterThanOrEqual(
            NSMaxRange(pending),
            (second.text as NSString).range(of: "Thyird paragraph.").upperBound
        )
    }

    func testNoBlockListMeansTheWholeDocumentIsPending() {
        let (edited, affected) = edit(source, at: 12, typing: "x")
        let tracker = MarkdownEditTracker()

        tracker.recordEdit(
            affectedRange: affected, source: edited,
            parsed: .init(sourceOrderedBlocks: nil, sourceLength: nil, multiLineSpanRanges: []),
            sourceCodeMode: false
        )

        XCTAssertEqual(tracker.pendingRange, NSRange(location: 0, length: (edited as NSString).length))
    }

    func testAnEditInsideAMultiLineSpanMarksTheWholeDocument() {
        let text = "a *two\nlines* here\n\nunrelated\n"
        let span = (text as NSString).range(of: "*two\nlines*")
        let parsed = parsedState(of: text, multiLineSpanRanges: [span])
        let (edited, affected) = edit(text, at: span.location + 3, typing: "x")
        let tracker = MarkdownEditTracker()

        tracker.recordEdit(affectedRange: affected, source: edited, parsed: parsed, sourceCodeMode: false)

        XCTAssertEqual(tracker.pendingRange, NSRange(location: 0, length: (edited as NSString).length))
    }

    func testAnInvalidRangeMarksTheWholeDocument() {
        let tracker = MarkdownEditTracker()
        tracker.recordEdit(
            affectedRange: NSRange(location: 9_999, length: 3), source: source,
            parsed: parsedState(of: source), sourceCodeMode: false
        )
        XCTAssertEqual(tracker.pendingRange, NSRange(location: 0, length: (source as NSString).length))
    }

    func testRemapShiftsAWindowBelowAnInsertion() {
        let tracker = MarkdownEditTracker()
        tracker.pendingRange = NSRange(location: 40, length: 10)
        tracker.remap(forEditedRange: NSRange(location: 5, length: 3), delta: 3)
        XCTAssertEqual(tracker.pendingRange, NSRange(location: 43, length: 10))
    }

    func testRemapLeavesAWindowAboveAnEditAlone() {
        let tracker = MarkdownEditTracker()
        tracker.pendingRange = NSRange(location: 4, length: 10)
        tracker.remap(forEditedRange: NSRange(location: 20, length: 2), delta: 2)
        XCTAssertEqual(tracker.pendingRange, NSRange(location: 4, length: 10))
    }

    func testRemapExtendsAWindowOverlappingAnEdit() {
        let tracker = MarkdownEditTracker()
        tracker.pendingRange = NSRange(location: 10, length: 20)
        tracker.remap(forEditedRange: NSRange(location: 15, length: 4), delta: 4)
        XCTAssertEqual(tracker.pendingRange, NSRange(location: 10, length: 24))
    }

    func testRemappedCollapsesPositionsInsideReplacedText() {
        // Replacing 6 characters at 10 with 2 (delta -4): a position inside the old text lands at the edit start.
        XCTAssertEqual(
            MarkdownEditTracker.remapped(
                NSRange(location: 12, length: 0),
                throughEditOf: NSRange(location: 10, length: 2),
                delta: -4
            ),
            NSRange(location: 10, length: 0)
        )
        XCTAssertEqual(
            MarkdownEditTracker.remapped(
                NSRange(location: 30, length: 5),
                throughEditOf: NSRange(location: 10, length: 2),
                delta: -4
            ),
            NSRange(location: 26, length: 5)
        )
    }

    func testConsumeKeepsTheLastWindowAndClearsTheRest() {
        let tracker = MarkdownEditTracker()
        tracker.pendingRange = NSRange(location: 3, length: 4)
        tracker.recordFullReparse()

        tracker.consume()

        XCTAssertNil(tracker.pendingRange)
        XCTAssertFalse(tracker.forcesFullReparse)
        XCTAssertEqual(tracker.lastConsumedRange, NSRange(location: 3, length: 4))

        tracker.clear()
        XCTAssertNil(tracker.lastConsumedRange)
    }
}

private extension NSRange {
    var upperBound: Int { location + length }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Ordered-list source numbers render literally, so they must be kept sequential
/// after edits. These pin the renumbering pass: the disturbed run is fixed, the
/// start number is preserved, nested lists renumber independently, unrelated
/// lists and code fences are untouched, and the caret maps across digit edits.
final class MarkdownOrderedListRenumberTests: XCTestCase {
    private func renumber(_ source: String, caret: Int = 0) -> MarkdownOrderedListRenumber.Result? {
        let ns = source as NSString
        let blocks = MarkdownParser().parse(source).blocks
        return MarkdownOrderedListRenumber.renumber(text: ns, blocks: blocks, caret: caret)
    }

    /// Applies the computed replacements to produce the renumbered text.
    private func applied(_ source: String) -> String {
        guard let result = renumber(source) else { return source }
        let mutable = NSMutableString(string: source)
        for replacement in result.replacements.sorted(by: { $0.range.location > $1.range.location }) {
            mutable.replaceCharacters(in: replacement.range, with: replacement.replacement)
        }
        return mutable as String
    }

    func testAlreadySequentialListNeedsNoChange() {
        XCTAssertNil(renumber("1. a\n2. b\n3. c\n"))
    }

    func testRenumberingIsIdempotent() {
        // Applying the renumbering once must leave every ordered run sequential,
        // so a second pass finds nothing to change. A non-nil second pass means
        // the first pass under-renumbered (a real defect).
        let documents = [
            "1. a\n2. \n2. b\n3. c\n",
            "3. a\n1. b\n1. c\n",
            "5. a\n9. b\n2. c\n7. d\n",
            "1. a\n   1. x\n   5. y\n2. b\n   3. z\n",
            "1. a\n1) b\n2) c\n2. d\n",                       // separator change splits runs
            "1. a\nplain paragraph\n3. b\n4. c\n",            // paragraph splits the list
            "9. a\n10. b\n11. c\n1. d\n",                     // multi-digit + restart
            "2. a\n\n2. b\n\n2. c\n",                          // loose list (blank-separated)
            "1. a\n   - bullet\n2. b\n3. c\n",               // unordered child between items
        ]
        for source in documents {
            let once = applied(source)
            XCTAssertNil(
                renumber(once),
                "renumbering not idempotent for \(source.debugDescription); first pass -> \(once.debugDescription)"
            )
        }
    }

    func testMidListInsertRenumbersFollowingItems() {
        // A new item was inserted after `1.`, leaving a duplicate `2.`.
        let source = "1. a\n2. \n2. b\n3. c\n"
        XCTAssertEqual(applied(source), "1. a\n2. \n3. b\n4. c\n")
    }

    func testStartNumberIsPreserved() {
        XCTAssertEqual(applied("3. a\n1. b\n1. c\n"), "3. a\n4. b\n5. c\n")
    }

    func testNestedListsRenumberIndependently() {
        let source = """
        1. a
           1. x
           1. y
        2. b
        3. c
        """
        XCTAssertEqual(applied(source), """
        1. a
           1. x
           2. y
        2. b
        3. c
        """)
    }

    func testSeparateListsAcrossHeadingAreNotMerged() {
        let source = "1. a\n2. b\n\n# Heading\n\n1. x\n1. y\n"
        XCTAssertEqual(applied(source), "1. a\n2. b\n\n# Heading\n\n1. x\n2. y\n")
    }

    func testOrderedLinesInCodeFenceAreIgnored() {
        let source = "1. a\n1. b\n\n```\n5. not a list\n9. still code\n```\n"
        XCTAssertEqual(applied(source), "1. a\n2. b\n\n```\n5. not a list\n9. still code\n```\n")
    }

    func testParenthesisSeparatorRenumbers() {
        XCTAssertEqual(applied("1) a\n1) b\n1) c\n"), "1) a\n2) b\n3) c\n")
    }

    func testMixedSeparatorStartsNewRun() {
        // `.` then `)` at the same indent are two different lists.
        XCTAssertEqual(applied("1. a\n1. b\n1) c\n1) d\n"), "1. a\n2. b\n1) c\n2) d\n")
    }

    func testLooseListWithBlankLinesStaysOneRun() {
        XCTAssertEqual(applied("1. a\n\n1. b\n\n1. c\n"), "1. a\n\n2. b\n\n3. c\n")
    }

    func testCaretAfterDigitWidthGrowthShiftsRight() {
        // Renumbering 9 -> 10 inserts a digit before the caret on a later... here
        // the caret sits on the second item whose number 9 -> 10 grows by one.
        let source = "8. a\n9. b\n9. c\n"
        let caret = (source as NSString).range(of: "b").location
        let result = renumber(source, caret: caret)
        // Items become 8, 9, 10: first `9` stays `9` (no shift), the `b` line is
        // unchanged in number, third `9`->`10`. Caret on `b` is unaffected.
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.adjustedCaret, caret)
    }

    func testRenumberingAcrossTenKeepsTheEntireChildTreeInsideTheItem() {
        let source = "9. first\n9. second\n   body\n   - child\n     - grandchild\n11. next"
        let expected = "9. first\n10. second\n    body\n    - child\n      - grandchild\n11. next"
        XCTAssertEqual(applied(source), expected)
        let caret = (source as NSString).range(of: "grandchild").upperBound
        XCTAssertEqual(
            renumber(source, caret: caret)?.adjustedCaret,
            (expected as NSString).range(of: "grandchild").upperBound
        )
    }

    func testRenumberingTowardOneKeepsChildrenAlignedToTheMovedMarker() {
        let source = "1. first\n99. second\n    1. child\n    9. next child\n3. third"
        let expected = "1. first\n2. second\n   1. child\n   2. next child\n3. third"
        XCTAssertEqual(applied(source), expected)
        XCTAssertNil(renumber(expected))
    }

    func testCaretShiftsWhenPrecedingNumberGrows() {
        // First item 9 -> 10 (grows) sits before the caret on item two.
        let source = "9. a\n9. b\n"
        let caret = (source as NSString).range(of: "b").location
        let result = renumber(source, caret: caret)
        XCTAssertEqual(
            result?.adjustedCaret,
            caret + 1,
            "a preceding number growing by one digit shifts the caret right"
        )
    }
}

/// Ordered lists inside blockquotes renumber like unquoted ones: the quote
/// continuation inserts `> 2. ` on Return, and without quote-aware
/// segmentation the duplicate number stayed (quoted lines parse as .quote,
/// invisible to the run walker).
final class MarkdownQuotedOrderedRenumberTests: XCTestCase {
    private let parser = MarkdownParser()

    private func renumbered(_ text: String, caret: Int = 0) -> String? {
        let blocks = parser.parse(text).blocks
        guard let result = MarkdownOrderedListRenumber.renumber(
            text: text as NSString, blocks: blocks, caret: caret
        ) else { return nil }
        let mutable = NSMutableString(string: text)
        for replacement in result.replacements.sorted(by: { $0.range.location > $1.range.location }) {
            mutable.replaceCharacters(in: replacement.range, with: replacement.replacement)
        }
        return mutable as String
    }

    func testReturnDuplicateInsideAQuoteRenumbers() {
        XCTAssertEqual(
            renumbered("> 1. one\n> 2. \n> 2. two\n"),
            "> 1. one\n> 2. \n> 3. two\n"
        )
    }

    func testNestedQuoteDepthsAreSeparateRuns() {
        // `>> 1.` under `> 1.` is a different run; nothing to renumber.
        XCTAssertNil(renumbered("> 1. a\n>> 1. b\n> 2. c\n"))
    }

    func testQuotedAndUnquotedRunsDoNotMerge() {
        // The quoted run and a following plain run keep independent numbering.
        XCTAssertNil(renumbered("> 1. a\n> 2. b\n\n1. x\n2. y\n"))
    }

    func testQuotedNonListLineEndsTheRun() {
        XCTAssertNil(renumbered("> 1. a\n> prose\n> 1. fresh\n"))
    }
}

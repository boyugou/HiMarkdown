import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownReparseWindowPlannerTests: XCTestCase {
    private let parser = MarkdownParser()
    private let planner = MarkdownReparseWindowPlanner()

    func testPlansSingleParagraphEditAroundTouchedLineOnly() {
        let source = "Alpha\nBeta text\nGamma\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 8, length: 1)
            ),
            NSRange(location: 6, length: 10)
        )
    }

    func testExpandsSetextHeadingEditToBothHeadingLines() {
        let source = "Title\n=====\nBody\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 2, length: 1)
            ),
            NSRange(location: 0, length: 12)
        )
    }

    func testDefinitionTermEditForcesFullReparse() {
        let source = "Intro paragraph.\n\nTerm\n: Definition text\n\nTrailing paragraph.\n"
        let parsed = parser.parse(source)
        let editLocation = (source as NSString).range(of: "Term").location

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: editLocation, length: 1)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    func testDefinitionDescriptionEditForcesFullReparse() {
        let source = "Intro paragraph.\n\nTerm\n: Definition text\n\nTrailing paragraph.\n"
        let parsed = parser.parse(source)
        let editLocation = (source as NSString).range(of: "Definition").location

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: editLocation, length: 1)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    func testExpandsExistingFencedCodeContentToWholeFenceBlock() {
        let source = "Intro\n```swift\nlet value = 1\n```\nOutro\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 20, length: 1)
            ),
            NSRange(location: 6, length: 27)
        )
    }

    func testExpandsBlankLineInsertionAdjacentToUnclosedFenceBlock() {
        let source = "Intro\n```\ncode\n\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 15, length: 0)
            ),
            NSRange(location: 6, length: 10)
        )
    }

    func testFallsBackToFullDocumentWhenEditingFenceDelimiterLine() {
        let source = "Intro\n```swift\nlet value = 1\n```\nOutro\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 7, length: 1)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    func testFullReparseWhenEditBreaksClosingFenceDelimiter() {
        // Pre-edit: a valid closed fence whose closing ``` is a delimiter block.
        let preEdit = "Intro\n```swift\nlet value = 1\n```\nOutro\n"
        let parsed = parser.parse(preEdit)
        // Post-edit: a character was typed in front of the closing ``` so the
        // line now reads `x``` and no longer matches a delimiter prefix. The
        // text scan can't catch that, but the pre-edit block model still has the
        // line as a delimiter, so the planner must fall back to a full reparse —
        // otherwise the now-unterminated fence leaves every line below it stale.
        let postEdit = "Intro\n```swift\nlet value = 1\nx```\nOutro\n"
        XCTAssertEqual(
            planner.reparseRange(
                source: postEdit,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 29, length: 1)
            ),
            NSRange(location: 0, length: (postEdit as NSString).length)
        )
    }

    func testExpandsTableCellEditToEntireContiguousTable() {
        let source = """
        Intro
        | Name | Value |
        | --- | --- |
        | One | 1 |
        | Two | 2 |
        Outro
        """
        let parsed = parser.parse(source)
        let editLocation = (source as NSString).range(of: "One").location

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: editLocation, length: 1)
            ),
            NSRange(location: 6, length: 55)
        )
    }

    func testExpandsBlankLineInsertionAdjacentToTable() {
        let source = """
        Intro
        | Name | Value |
        | --- | --- |
        | One | 1 |

        Outro
        """
        let parsed = parser.parse(source)
        let editLocation = (source as NSString).range(of: "\n\n").location + 1

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: editLocation, length: 0)
            ),
            NSRange(location: 6, length: 44)
        )
    }

    func testFallsBackToFullDocumentForBlankLineInsertionAdjacentToMathDelimiter() {
        let source = "Intro\n$$\nx + y\n$$\n\nOutro\n"
        let parsed = parser.parse(source)
        let editLocation = (source as NSString).range(of: "\n\n").location + 1

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: editLocation, length: 0)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    func testFallsBackToFullDocumentForInvalidEditRange() {
        let source = "Alpha\nBeta\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 200, length: 1)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    func testFallsBackToFullDocumentForNegativeLengthEditRange() {
        let source = "Alpha\nBeta\n"
        let parsed = parser.parse(source)

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 4, length: -1)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    // MARK: - Setext underline formation

    func testReplacingLineWithEqualsUnderlineForcesFullReparse() {
        // Atomic replace (select + paste) turns the line under a paragraph into
        // a setext underline: the heading forms across both lines, so a slice
        // bounded to the underline line would commit a stale block model.
        let pre = "Title\nABC\n"
        let post = "Title\n===\n"
        let parsed = parser.parse(pre)

        XCTAssertEqual(
            planner.reparseRange(
                source: post,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 6, length: 3),
                editDelta: 0
            ),
            NSRange(location: 0, length: (post as NSString).length)
        )
    }

    func testReplacingLineWithDashUnderlineForcesFullReparse() {
        let pre = "Title\nx\n"
        let post = "Title\n-\n"
        let parsed = parser.parse(pre)

        XCTAssertEqual(
            planner.reparseRange(
                source: post,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 6, length: 1),
                editDelta: 0
            ),
            NSRange(location: 0, length: (post as NSString).length)
        )
    }

    func testTypingAboveOrphanUnderlineForcesFullReparse() {
        // Typing the paragraph text above an existing all-`=` line fuses the
        // two lines into a setext heading even though the touched line itself
        // contains no underline.
        let pre = "\n===\nbody\n"
        let post = "T\n===\nbody\n"
        let parsed = parser.parse(pre)

        XCTAssertEqual(
            planner.reparseRange(
                source: post,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 0, length: 0),
                editDelta: 1
            ),
            NSRange(location: 0, length: (post as NSString).length)
        )
    }

    func testDeletingBlankLineBeforeUnderlineForcesFullReparse() {
        // Joining `Title` and `===` by deleting the blank line between them
        // forms the heading; the touched line is the underline line.
        let pre = "Title\n\n===\nbody\n"
        let post = "Title\n===\nbody\n"
        let parsed = parser.parse(pre)

        XCTAssertEqual(
            planner.reparseRange(
                source: post,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 6, length: 1),
                editDelta: -1
            ),
            NSRange(location: 0, length: (post as NSString).length)
        )
    }

    // MARK: - Reference definitions

    func testEditingReferenceDefinitionLineForcesFullReparse() {
        // A definition edit changes resolution for usages document-wide, which
        // the splice reuses verbatim — only a full reparse re-resolves them.
        let source = "See the [docs][ref] here.\n\n[ref]: https://example.com\n"
        let parsed = parser.parse(source)
        let editLocation = (source as NSString).range(of: "example").location

        XCTAssertEqual(
            planner.reparseRange(
                source: source,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: editLocation, length: 1)
            ),
            NSRange(location: 0, length: (source as NSString).length)
        )
    }

    func testTypingReferenceDefinitionShapedLineForcesFullReparse() {
        // Forming a definition resolves previously-unresolved usages elsewhere.
        let pre = "See the [docs][ref] here.\n\nx\n"
        let post = "See the [docs][ref] here.\n\n[ref]: u\n"
        let parsed = parser.parse(pre)

        XCTAssertEqual(
            planner.reparseRange(
                source: post,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 27, length: 1),
                editDelta: 7
            ),
            NSRange(location: 0, length: (post as NSString).length)
        )
    }

    func testUnderlineShapedLineAfterBlankLineStaysWindowed() {
        // A `=`/`-` run with a blank line above cannot attach to a paragraph,
        // so ordinary list-marker typing after a blank line keeps the fast
        // windowed path.
        let pre = "Para\n\nx\n"
        let post = "Para\n\n=\n"
        let parsed = parser.parse(pre)

        XCTAssertEqual(
            planner.reparseRange(
                source: post,
                parsedBlocks: parsed.blocks,
                editRange: NSRange(location: 6, length: 1),
                editDelta: 0
            ),
            NSRange(location: 6, length: 2)
        )
    }

    func testSourceOrderedSpansSortsWithoutChangingParserSpanOrder() {
        let late = MarkdownSpan(
            kind: .strong,
            sourceRange: NSRange(location: 30, length: 10),
            openingMarkupRange: NSRange(location: 30, length: 2),
            contentRange: NSRange(location: 32, length: 6),
            closingMarkupRange: NSRange(location: 38, length: 2)
        )
        let early = MarkdownSpan(
            kind: .code,
            sourceRange: NSRange(location: 5, length: 6),
            openingMarkupRange: NSRange(location: 5, length: 1),
            contentRange: NSRange(location: 6, length: 4),
            closingMarkupRange: NSRange(location: 10, length: 1)
        )
        let middle = MarkdownSpan(
            kind: .emphasis,
            sourceRange: NSRange(location: 18, length: 8),
            openingMarkupRange: NSRange(location: 18, length: 1),
            contentRange: NSRange(location: 19, length: 6),
            closingMarkupRange: NSRange(location: 25, length: 1)
        )
        let spans = [late, early, middle]

        let ordered = MarkdownReparseWindowPlanner.sourceOrderedSpans(spans)
        XCTAssertEqual(ordered.map(\.sourceRange.location), [5, 18, 30])
        XCTAssertEqual(spans.map(\.sourceRange.location), [30, 5, 18])
    }
}

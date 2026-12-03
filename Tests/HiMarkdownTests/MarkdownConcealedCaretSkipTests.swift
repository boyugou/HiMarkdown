import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Arrow keys step over concealed (near-zero-width) markup delimiters in one
/// press, so the caret never appears to stall inside hidden `**`/`` ` ``/`](url)`.
@MainActor
final class MarkdownConcealedCaretSkipTests: XCTestCase {
    private func laidOut(_ source: String, renderCaret: Int) throws -> MarkdownTextView {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 700, height: 400)
        textView.textContainer?.size = NSSize(width: 660, height: 1_000_000)
        editor.container.updateText(source)
        // Render with the caret outside the span so its markup stays concealed.
        textView.setSelectedRange(NSRange(location: renderCaret, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(textView.layoutManager).ensureLayout(for: try XCTUnwrap(textView.textContainer))
        return textView
    }

    func testMoveRightSkipsConcealedOpeningDelimiters() throws {
        // "a **b** c": opening ** at 2-3, content b at 4, closing ** at 5-6.
        let textView = try laidOut("a **b** c", renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 2, length: 0)) // just before the opening **
        textView.moveRight(nil)
        XCTAssertEqual(textView.selectedRange().location, 4, "one press steps over both * to land before 'b'")
    }

    func testMoveLeftSkipsConcealedClosingDelimiters() throws {
        let textView = try laidOut("a **b** c", renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 7, length: 0)) // just after the closing **
        textView.moveLeft(nil)
        XCTAssertEqual(textView.selectedRange().location, 5, "one press steps back over both * to land after 'b'")
    }

    func testMoveRightDoesNotOverSkipPlainText() throws {
        let textView = try laidOut("hello world", renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        textView.moveRight(nil)
        XCTAssertEqual(textView.selectedRange().location, 3, "plain text advances exactly one character")
    }

    func testSkipLeavesRangeSelectionUntouched() throws {
        let textView = try laidOut("a **b** c", renderCaret: 0)
        // A non-empty selection (Shift-arrow style) must keep its literal extent.
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        textView.skipConcealedMarkup(forward: true)
        // With a plain caret at the opening **, skip advances to content.
        XCTAssertEqual(textView.selectedRange().location, 4)
    }

    func testVerticalMovementCrossesRenderedBlocksWithoutEditingTheirMarkers() throws {
        for newline in ["\n", "\r\n"] {
            for marker in ["[toc]", "---"] {
                let before = "## Above"
                let after = "Below"
                let separator = newline + newline
                let source = before + separator + marker + separator + after
                let textView = try laidOut(source, renderCaret: source.utf16.count)
                let ns = source as NSString
                textView.setSelectedRange(NSRange(location: ns.range(of: after).location, length: 0))
                textView.moveUp(nil)
                XCTAssertLessThanOrEqual(textView.selectedRange().location, before.utf16.count, "Up across \(marker)")
                textView.setSelectedRange(NSRange(location: before.utf16.count, length: 0))
                textView.moveDown(nil)
                XCTAssertGreaterThanOrEqual(textView.selectedRange().location, ns.range(of: after).location, "Down across \(marker)")
                textView.insertText("x", replacementRange: textView.selectedRange())
                XCTAssertTrue(textView.string.contains(separator + marker + separator))
            }
        }
    }

    func testGeneratedBlocksAreSkippedInBothDirectionsAndAtDocumentEdges() throws {
        let source = "## Above\n\n[toc]\n\n---\n\nBelow"
        let view = try laidOut(source, renderCaret: 0)
        let toc = (source as NSString).range(of: "[toc]")
        let rule = (source as NSString).range(of: "---")
        let below = (source as NSString).range(of: "Below").location
        XCTAssertEqual(view.generatedBlockCaretRedirect(at: toc.location), below)
        XCTAssertEqual(view.generatedBlockCaretRedirect(at: rule.upperBound, forward: false), 8)
        view.setSelectedRange(NSRange(location: toc.location, length: 0))
        view.moveRight(nil)
        XCTAssertEqual(view.selectedRange().location, below)
        view.setSelectedRange(NSRange(location: rule.upperBound, length: 0))
        view.moveLeft(nil)
        XCTAssertEqual(view.selectedRange().location, 8)

        for ending in ["", "\n"] {
            let trailing = "## Above\n\n[toc]" + ending
            let trailingView = try laidOut(trailing, renderCaret: 0)
            XCTAssertEqual(trailingView.generatedBlockCaretRedirect(at: 11), ending.isEmpty ? 8 : trailing.utf16.count)
        }

        let noHeadings = try laidOut("[toc]", renderCaret: 0)
        XCTAssertNil(noHeadings.generatedBlockCaretRedirect(at: 2), "An unrendered directive still edits like text")
    }

    func testWordAndParagraphSelectionCannotSelectTheFrozenTableCarrier() throws {
        let source = "Top\n\n| Name | Note |\n| --- | --- |\n| Alpha | One |\n\nBottom"
        let sourceText = source as NSString
        let carrier = sourceText.range(of: "| Name").location
        let below = sourceText.range(of: "Bottom").location
        for granularity: NSSelectionGranularity in [.selectByWord, .selectByParagraph] {
            let view = try laidOut(source, renderCaret: sourceText.length)
            let range = view.selectionRange(
                forProposedRange: NSRange(location: carrier, length: 0),
                granularity: granularity
            )
            XCTAssertEqual(range, NSRange(location: below, length: 0))
            view.setSelectedRange(range)
            view.insertText("x", replacementRange: view.selectedRange())
            XCTAssertEqual(view.string, source.replacingOccurrences(of: "Bottom", with: "xBottom"))
        }
    }

    func testArrowRightSkipsOverAFrozenTable() throws {
        let source = "ab\n\n| H | I |\n| --- | --- |\n| x | y |\n\ncd"
        let textView = try laidOut(source, renderCaret: 0) // caret outside → table frozen, carrier glyph present
        let ns = source as NSString
        let carrier = ns.range(of: "| H | I |").location
        let lastRowEnd = NSMaxRange(ns.range(of: "| x | y |"))

        // Caret at the table's carrier, arrow right: the caret steps over the
        // whole concealed table in one press rather than crawling its pipe rows
        // (which is what produced the giant-caret / weird-arrow behavior).
        textView.setSelectedRange(NSRange(location: carrier, length: 0))
        textView.moveRight(nil)
        XCTAssertGreaterThanOrEqual(
            textView.selectedRange().location, lastRowEnd,
            "one arrow press skips past the entire frozen table"
        )
    }

    func testArrowsMoveToTheIntendedDocumentEdgeWhenATableIsFirstOrLast() throws {
        let table = "| A | B |\n| --- | --- |\n| One | Two |"
        let trailing = "Before\n\n" + table
        let trailingView = try laidOut(trailing, renderCaret: 0)
        trailingView.setSelectedRange(NSRange(location: "Before\n\n".utf16.count, length: 0))
        trailingView.moveRight(nil)
        XCTAssertEqual(trailingView.selectedRange().location, trailing.utf16.count)

        let leading = table + "\n\nAfter"
        let leadingView = try laidOut(leading, renderCaret: leading.utf16.count)
        leadingView.setSelectedRange(NSRange(location: 2, length: 0))
        leadingView.moveLeft(nil)
        XCTAssertEqual(leadingView.selectedRange().location, 0)
    }

    func testArrowRightSkipsOverAFrozenQuotedTable() throws {
        // A quoted (blockquote) table grids the same way a top-level one does, so
        // an arrow press inside it must step over the whole frozen block rather
        // than trap the caret among its concealed `>`-prefixed rows.
        let source = "ab\n\n> | H | I |\n> | --- | --- |\n> | x | y |\n\ncd"
        let textView = try laidOut(source, renderCaret: 0)
        let ns = source as NSString
        let carrier = ns.range(of: "| H | I |").location
        let lastRowEnd = NSMaxRange(ns.range(of: "| x | y |"))
        textView.setSelectedRange(NSRange(location: carrier, length: 0))
        textView.moveRight(nil)
        XCTAssertGreaterThanOrEqual(
            textView.selectedRange().location, lastRowEnd,
            "one arrow press skips past the entire frozen quoted table"
        )
    }

    func testFrozenQuotedTableBlockSpansEveryRow() throws {
        let source = "ab\n\n> | H | I |\n> | --- | --- |\n> | x | y |\n\ncd"
        let textView = try laidOut(source, renderCaret: 0)
        let ns = source as NSString
        let inside = ns.range(of: "x | y").location
        let block = try XCTUnwrap(textView.frozenTableBlock(containing: inside))
        XCTAssertEqual(block.location, ns.range(of: "> | H | I |").location, "block starts at the first quoted row")
        XCTAssertEqual(NSMaxRange(block), NSMaxRange(ns.range(of: "| x | y |")), "block ends at the last row's content")
    }

    func testPlainQuoteLineIsNotAFrozenQuotedTable() throws {
        let source = "> just a quote, not a table\n\nafter"
        let textView = try laidOut(source, renderCaret: 0)
        let loc = (source as NSString).range(of: "quote").location
        XCTAssertNil(textView.frozenTableBlock(containing: loc),
                     "a quoted paragraph has no carrier glyph, so it is not skipped")
    }

    func testClickOnConcealedCodeFenceRedirectsToContent() throws {
        let source = "Intro\n\n```swift\nlet x = 1\n```\n\nAfter"
        let textView = try laidOut(source, renderCaret: 0) // caret in Intro, fences concealed
        let ns = source as NSString
        let openingFence = ns.range(of: "```swift").location
        let content = ns.range(of: "let x = 1").location
        let closingFence = ns.range(of: "```\n\nAfter").location

        XCTAssertEqual(
            textView.codeFenceContentRedirect(forCharacterIndex: openingFence),
            content,
            "a click on the opening fence lands at the first content character"
        )
        XCTAssertEqual(
            textView.codeFenceContentRedirect(forCharacterIndex: closingFence),
            content + ("let x = 1" as NSString).length,
            "a click on the closing fence lands at the end of the last content line"
        )
        XCTAssertNil(
            textView.codeFenceContentRedirect(forCharacterIndex: content + 2),
            "a click on the code content itself does not redirect"
        )
    }

    func testMoveLeftStepsCleanlyBeforeAnInlineMathGlyph() throws {
        // "a $x$ b": the inline-math span `$x$` is at 2-4 and renders as one
        // concealed glyph. Moving left from just after it must land before the
        // whole glyph (location 2), not stall inside it between the carrier `$`
        // and its collapsed tail (the old location 3).
        let textView = try laidOut("a $x$ b", renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 5, length: 0)) // just after the closing $
        textView.moveLeft(nil)
        XCTAssertEqual(textView.selectedRange().location, 2, "one press steps fully before the inline-math glyph")
    }

    func testMoveRightStepsCleanlyPastAnInlineMathGlyph() throws {
        let textView = try laidOut("a $x$ b", renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 2, length: 0)) // just before the opening $
        textView.moveRight(nil)
        XCTAssertEqual(textView.selectedRange().location, 5, "one press steps fully past the inline-math glyph")
    }

    func testCollapsedParagraphSeparatorClickResolvesToNextVisibleParagraph() throws {
        let source = "First paragraph.\n\nSecond paragraph."
        let textView = try laidOut(source, renderCaret: 0)
        let separatorLocation = (source as NSString).range(of: "\n\n").location + 1

        let resolved = textView.paragraphSeparatorCaretLocation(forCharacterIndex: separatorLocation)

        XCTAssertEqual(resolved, separatorLocation + 1)
    }

    func testCollapsedParagraphSeparatorSelectionChangeNormalizesToVisibleParagraph() throws {
        let source = "First paragraph.\n\nSecond paragraph."
        let textView = try laidOut(source, renderCaret: 0)
        let separatorLocation = (source as NSString).range(of: "\n\n").location + 1

        textView.setSelectedRange(NSRange(location: separatorLocation, length: 0))

        XCTAssertEqual(textView.selectedRange().location, separatorLocation + 1)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A table or code block written inside a blockquote must sit *inside* the quote
/// — indented past the quote bar — not draw from the column edge over the rail.
/// Otherwise the grid/panel covers the bar and the rail reads as broken around
/// the nested construct.
final class MarkdownQuotedBlockIndentLayoutTests: XCTestCase {
    @MainActor
    private func layOut(_ source: String, caretLocation: Int = 0) throws -> MarkdownTextView {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 820, height: 700))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 820, height: 700)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: caretLocation, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))
        return textView
    }

    @MainActor
    func testQuotedCodePanelIsIndentedPastTheQuoteBar() throws {
        let textView = try layOut("> ```go\n> package main\n> func main() {}\n> ```\n")
        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        // The panel starts where the text of the quote does.
        XCTAssertEqual(panel.style.leadingInset, textView.pageMetrics.quoteIndent, accuracy: 0.5)
        XCTAssertGreaterThan(
            panel.rect.minX,
            textView.textContainerOrigin.x + 14,
            "quoted code panel must clear the quote bar"
        )
    }

    @MainActor
    func testQuotedTableGridIsIndentedPastTheQuoteBar() throws {
        // Caret placed past the table (not the default location 0, which the
        // table itself starts at) so the grid stays frozen rather than
        // revealing its editable source — this test is about the frozen
        // grid's geometry, not the reveal-on-caret-entry behavior.
        let source = "> | k | v |\n> | - | - |\n> | 1 | one |\n> | 2 | two |\n"
        let textView = try layOut(source, caretLocation: (source as NSString).length)
        let table = try XCTUnwrap(textView.blockImageGlyphDrawRects().first)
        XCTAssertGreaterThan(
            table.rect.minX,
            textView.textContainerOrigin.x + 14,
            "quoted table grid must clear the quote bar"
        )
    }

    @MainActor
    func testQuotedTableHeaderLineCapsToTheImageHeight() throws {
        // A line's paragraph style comes from its FIRST character — the concealed
        // `>` marker, which carries the normal quote paragraph (no line-height cap).
        // The quoted-table carrier must apply its image-height cap to the WHOLE
        // line, or the huge carrier font balloons the line ~1.15x and adds a
        // phantom gap below the table.
        let source = "> | k | v |\n> | - | - |\n> | 1 | one |\n> | 2 | two |\n"
        let textView = try layOut(source, caretLocation: (source as NSString).length)
        let table = try XCTUnwrap(textView.blockImageGlyphDrawRects().first)
        let storage = try XCTUnwrap(textView.textStorage)
        let para = try XCTUnwrap(storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(
            para.maximumLineHeight,
            table.rect.height,
            accuracy: 1.0,
            "the quoted table's first line is capped to the image height, not left at the normal quote line height"
        )
        let line = (source as NSString).lineRange(for: NSRange(location: 0, length: 0))
        for index in line.location..<NSMaxRange(line) {
            XCTAssertEqual(
                storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle,
                para
            )
        }
    }

    /// A quote has no right edge of its own, so code in it ends where all code ends. In a callout
    /// it keeps the same distance to the panel around it as the text.
    @MainActor
    func testQuotedCodePanelEndsAtTheEdgeOfWhatContainsIt() throws {
        let code = "> ```go\n> package main\n> ```\n"
        let quoted = try layOut(code)
        let column = quoted.textContainerOrigin.x + (try XCTUnwrap(quoted.textContainer)).size.width
        XCTAssertEqual(try XCTUnwrap(quoted.codeBlockPanels().first).rect.maxX, column, accuracy: 0.5)

        let callout = try layOut("> [!NOTE]\n" + code)
        XCTAssertEqual(
            try XCTUnwrap(callout.codeBlockPanels().first).rect.maxX,
            column - callout.pageMetrics.calloutTrailingPadding, accuracy: 0.5
        )
    }

    @MainActor
    func testUnquotedCodePanelStaysAtTheColumnEdge() throws {
        let textView = try layOut("```go\npackage main\nfunc main() {}\n```\n")
        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        XCTAssertEqual(panel.style.leadingInset, 0, "an unquoted code panel has no quote inset")
        XCTAssertLessThan(
            panel.rect.minX,
            textView.textContainerOrigin.x + 10,
            "unquoted panel sits at the column edge"
        )
    }
}

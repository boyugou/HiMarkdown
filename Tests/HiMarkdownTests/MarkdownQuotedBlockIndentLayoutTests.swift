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
        // The bar is painted at origin.x + 6 (width 4); a quoted panel inset by the
        // quote step (18) starts well past it, leaving the rail visible.
        XCTAssertEqual(panel.style.leadingInset, MarkdownAttributeRenderer.quoteIndentStep, accuracy: 0.5)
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

    @MainActor
    func testQuotedCodePanelIsHorizontallySymmetric() throws {
        let textView = try layOut("> ```go\n> package main\n> func main() {}\n> ```\n")
        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        let origin = textView.textContainerOrigin
        let containerWidth = try XCTUnwrap(textView.textContainer).size.width
        let margin = MarkdownCodeBlockMetrics.panelHorizontalMargin
        // Both edges inset past the base panel margins by the same quote step, so
        // the panel sits symmetrically inside the quote body instead of running its
        // right edge out to the column.
        let leftInset = panel.rect.minX - (origin.x + margin)
        let rightInset = (origin.x + containerWidth - margin) - panel.rect.maxX
        XCTAssertEqual(leftInset, rightInset, accuracy: 0.5, "quoted code panel must be inset equally on both sides")
        XCTAssertEqual(leftInset, MarkdownAttributeRenderer.quoteIndentStep, accuracy: 0.5)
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

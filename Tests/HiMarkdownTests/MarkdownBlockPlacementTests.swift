import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Where tables, panels and contents lists are drawn in the text column.
@MainActor
final class MarkdownBlockPlacementTests: XCTestCase {
    private func layOut(_ source: String) throws -> MarkdownTextView {
        let frame = NSRect(x: 0, y: 0, width: 820, height: 700)
        let container = MarkdownTextViewContainer(frame: frame)
        let textView = container.textView
        textView.frame = frame
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        // The app's delegate shrinks the used rect of these lines for the caret.
        textView.layoutManager?.delegate = container.spellCheckLayoutDelegate
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))
        return textView
    }

    private func usedRect(of text: String, in view: MarkdownTextView) throws -> NSRect {
        let layout = try XCTUnwrap(view.layoutManager)
        let glyph = layout.glyphIndexForCharacter(at: (view.string as NSString).range(of: text).location)
        return layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
    }

    func testBlocksShareTheEdgesOfTheTextColumn() throws {
        let cells = String(repeating: "wide cell text ", count: 6)
        let source = "Text\n\n```\ncode\n```\n\n| A | B |\n| --- | --- |\n| \(cells) | \(cells) |\n\nText\n"
        let view = try layOut(source)
        let column = try XCTUnwrap(view.textContainer).size.width
        let left = view.textContainerOrigin.x
        let panel = try XCTUnwrap(view.codeBlockPanels().first).rect
        let table = try XCTUnwrap(view.blockImageGlyphDrawRects().first).rect
        for rect in [panel, table] {
            XCTAssertEqual(rect.minX, left, accuracy: 0.5)
            XCTAssertEqual(rect.maxX, left + column, accuracy: 1)
        }
    }

    func testAContentsListKeepsItsRoomAndItsTitlesCanBeClicked() throws {
        let source = "Before\n\n[toc]\n\n# One\n\n## Two\n"
        let view = try layOut(source)
        let rows = view.tableOfContentsRowDrawItems()
        let text = try usedRect(of: "Before", in: view)
        let heading = try usedRect(of: "One", in: view)
        XCTAssertEqual(rows.count, 2)
        for row in rows {
            XCTAssertGreaterThan(row.rect.minY, text.maxY + 6)
            XCTAssertLessThan(row.rect.maxY, heading.minY)
            let end = NSPoint(x: row.rect.maxX - 2, y: row.rect.midY)
            XCTAssertEqual(view.tableOfContentsHeadingLocation(forClickAt: end), row.row.entry.sourceLocation)
        }
    }

    func testATableHasTheSameRoomAboveAndBelow() throws {
        let view = try layOut("Before\n\n| A | B |\n| --- | --- |\n| c | d |\n\nAfter\n")
        let table = try XCTUnwrap(view.blockImageGlyphDrawRects().first).rect
        let above = try table.minY - usedRect(of: "Before", in: view).maxY
        let below = try usedRect(of: "After", in: view).minY - table.maxY
        XCTAssertGreaterThanOrEqual(above, 12)
        XCTAssertGreaterThanOrEqual(below, 12)
        XCTAssertEqual(above, below, accuracy: 8, "A paragraph also has its own space after it")
    }
}

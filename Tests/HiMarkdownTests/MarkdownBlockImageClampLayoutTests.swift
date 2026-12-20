import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A block-image glyph (table grid / block math / mermaid) must never draw past
/// the current text column's right edge, even when its baked `drawSize` was
/// rendered for a wider column than the one live at draw time (a resize the
/// carrier's render did not rebuild for, or a render-width/inset desync). The
/// draw clamps to the live container width, so the trailing table columns cannot
/// be clipped off the right edge.
final class MarkdownBlockImageClampLayoutTests: XCTestCase {
    @MainActor
    func testTableGridDoesNotOverflowANarrowerLiveColumn() throws {
        let source = """
        | Left | Center | Right |
        | :--- | :----: | ----: |
        | a    | b      | c     |
        | longer cell | mid | 42 |
        """
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1000, height: 600))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1000, height: 600)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let wideRect = try XCTUnwrap(textView.blockImageGlyphDrawRects().first?.rect)

        // Shrink the live column WITHOUT re-rendering the table — the stale-width
        // scenario. The drawn grid must still fit inside the narrower container.
        let textContainer = try XCTUnwrap(textView.textContainer)
        textContainer.size = NSSize(width: 360, height: 1_000_000)
        textView.layoutManager?.ensureLayout(for: textContainer)

        let narrowRect = try XCTUnwrap(textView.blockImageGlyphDrawRects().first?.rect)
        let rightEdge = textView.textContainerOrigin.x + textContainer.size.width
        XCTAssertLessThanOrEqual(
            narrowRect.maxX,
            rightEdge,
            "the grid must not draw past the narrowed column's right edge"
        )
        XCTAssertLessThan(narrowRect.width, wideRect.width, "the grid scales down to fit the narrower column")
        XCTAssertEqual(
            narrowRect.width / narrowRect.height,
            wideRect.width / wideRect.height,
            accuracy: 0.02,
            "the grid scales uniformly (aspect preserved)"
        )
    }
}

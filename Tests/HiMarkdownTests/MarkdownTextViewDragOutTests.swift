import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Regression guard for `MarkdownTextView.mouseDown`'s selection-drag-out
/// fallthrough. AppKit's built-in `NSTextView` drag-out (dragging selected
/// text to Finder, Mail, another app, etc.) only fires when `mouseDown` on an
/// existing selection defers to `super`, which leaves the selection intact
/// for AppKit's own tracking loop to turn into a drag session. If a future
/// change widened one of `mouseDown`'s early-return branches (checkbox
/// toggle, table cell, code-fence redirect, etc.) to also match a plain click
/// on ordinary body text, that would silently break drag-out by intercepting
/// the click before it ever reaches `super.mouseDown`.
///
/// This does not drive a real `mouseDown(with:)` call: `NSTextView`'s
/// `super.mouseDown` implementation enters AppKit's own modal-like tracking
/// loop (`NSApp.nextEvent(matching:...)`, confirmed by sampling a hung test
/// run — it parks in `_DPSNextEvent` waiting for a `mouseUp`/`mouseDragged`
/// that a synthetic single-shot test session never reliably supplies),
/// so invoking it here is a flakiness/hang risk, not a meaningful signal.
/// Instead, this test proves the same guarantee `mouseDown`'s own early-return
/// chain relies on: for a plain click on ordinary body text, none of its
/// guard conditions fire — which is precisely what makes execution fall
/// through to the final `super.mouseDown(with:)` line.
@MainActor
final class MarkdownTextViewDragOutTests: XCTestCase {
    private func editor(_ source: String) -> MarkdownTextView {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 700, height: 400)
        textView.textContainer?.size = NSSize(width: 660, height: 1_000_000)
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        return textView
    }

    /// Point at the visual center of `range`'s bounding rect, in `textView`'s
    /// own coordinate space, matching what `characterIndexForInsertion(at:)`
    /// expects.
    private func point(for range: NSRange, in textView: MarkdownTextView) throws -> NSPoint {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textView.textContainerOrigin.x
        rect.origin.y += textView.textContainerOrigin.y
        return NSPoint(x: rect.midX, y: rect.midY)
    }

    func testPlainClickOnOrdinaryBodyTextTriggersNoneOfMouseDownsInterceptGuards() throws {
        let source = "The quick brown fox jumps over the lazy dog."
        let textView = editor(source)
        let selection = (source as NSString).range(of: "quick brown fox")
        textView.setSelectedRange(selection)

        let clickPoint = try point(for: (source as NSString).range(of: "brown"), in: textView)
        let characterLocation = textView.characterIndexForInsertion(at: clickPoint)

        // Mirrors mouseDown's own early-return chain exactly (MarkdownTextView.swift):
        // every guard here must be false/nil for a plain click on ordinary text,
        // which is what proves control reaches `super.mouseDown(with:)`.
        XCTAssertFalse(
            textView.markdownContainer?.openLink(at: characterLocation) ?? false,
            "ordinary body text is not a link"
        )
        XCTAssertFalse(
            textView.markdownContainer?.toggleTaskListCompletion(at: characterLocation) ?? false,
            "ordinary body text is not a task checkbox"
        )
        XCTAssertNil(
            textView.tableOfContentsHeadingLocation(forClickAt: clickPoint),
            "ordinary body text is not a [toc] row"
        )
        XCTAssertNil(textView.imagePreview(at: clickPoint), "ordinary body text is not an image")
        XCTAssertFalse(
            textView.handleCodeLanguageLabelClick(at: clickPoint),
            "ordinary body text is not a code block's language label"
        )
        XCTAssertFalse(
            textView.handleTableCellClick(at: clickPoint),
            "ordinary body text is not a table cell"
        )
        XCTAssertFalse(
            textView.handleBlockImageGlyphClick(at: clickPoint),
            "ordinary body text is not a block image glyph"
        )
        XCTAssertNil(
            textView.paragraphSeparatorCaretLocation(forCharacterIndex: characterLocation),
            "ordinary body text has no paragraph-separator caret redirect"
        )
        XCTAssertNil(
            textView.codeFenceContentRedirect(forCharacterIndex: characterLocation),
            "ordinary body text has no code-fence caret redirect"
        )

        // None of the guards fired, so mouseDown never intercepted the click,
        // and the selection this test set up is still exactly as it was.
        XCTAssertEqual(textView.selectedRange(), selection)
    }
}

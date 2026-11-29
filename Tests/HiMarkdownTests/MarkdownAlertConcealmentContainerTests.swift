import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An alert/callout is one `.alert` block spanning all its lines; a
/// caret anywhere inside reveals the whole callout (the leading `>` markers turn
/// from concealed to visible source). A selection-only partial render must widen
/// its apply window to the WHOLE alert, or only the caret's line re-reveals while
/// the sibling body lines keep their stale concealed `>`.
@MainActor
final class MarkdownAlertConcealmentContainerTests: XCTestCase {
    private func markerForeground(_ container: MarkdownTextViewContainer, at marker: String) -> NSColor? {
        let s = container.textView.string as NSString
        let loc = s.range(of: marker).location
        guard loc != NSNotFound, let storage = container.textView.textStorage, loc < storage.length else { return nil }
        return storage.attribute(.foregroundColor, at: loc, effectiveRange: nil) as? NSColor
    }

    func testEnteringMultiLineAlertRevealsEveryBodyMarker() {
        let container = MarkdownTextViewContainer()
        let filler = String(repeating: "A filler paragraph of prose text here.\n\n", count: 12)
        let alert = "> [!NOTE]\n> body line one\n> body line two\n> body line three\n"
        let source = filler + alert + "\n" + filler
        container.updateText(source)
        // Caret well outside the alert: the callout is concealed, so every body
        // `>` marker is collapsed to clear.
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(markerForeground(container, at: "> body line three"), NSColor.clear,
                       "precondition: body markers start concealed while the caret is outside the callout")

        // Enter the callout at its FIRST body line. The selection-only apply window
        // is the union of the previous (document-start) and current carets, i.e.
        // [start ... body line one] — it covers the title and the first body line
        // but NOT the body lines below, which is exactly where a missing alert
        // window-expansion shows: those lower lines keep their stale concealed `>`.
        let caret = (container.textView.string as NSString).range(of: "body line one").location
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        // The whole callout is now revealed, so the LAST body line's `>` (below the
        // caret, outside the naive window) must no longer be concealed.
        XCTAssertNotEqual(markerForeground(container, at: "> body line three"), NSColor.clear,
                          "entering the callout left a sibling body line's `>` marker stale-concealed")
        XCTAssertEqual(markerForeground(container, at: "> body line one"),
                       markerForeground(container, at: "> body line three"),
                       "body markers reveal inconsistently across the callout after caret entry")
    }
}

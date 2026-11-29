import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A frozen block-marker run (heading `# `, bullet/task marker, quote `> `
/// run) never reveals, so a caret resting inside it sits at the same pixel
/// position as the content start while typing there rewrites the marker
/// (`x# Heading`). The selection normalizer snaps such carets to the content
/// start, and left-arrow steps past the forbidden positions on its own.
@MainActor
final class MarkdownFrozenBlockMarkupCaretTests: XCTestCase {
    private func laidOut(_ source: String, renderCaret: Int) throws -> MarkdownTextView {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 700, height: 400)
        textView.textContainer?.size = NSSize(width: 660, height: 1_000_000)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: renderCaret, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(textView.layoutManager).ensureLayout(for: try XCTUnwrap(textView.textContainer))
        return textView
    }

    func testCaretInsideHeadingMarkerSnapsToContentStart() throws {
        let textView = try laidOut("# Heading\n\nBody text.\n", renderCaret: 12)
        for caret in [0, 1] {
            textView.setSelectedRange(NSRange(location: caret, length: 0))
            XCTAssertTrue(textView.normalizeFrozenBlockMarkupCaretIfNeeded(), "caret \(caret)")
            XCTAssertEqual(textView.selectedRange().location, 2, "caret \(caret) snaps to heading content")
        }
    }

    func testCaretAtHeadingContentStartIsLeftAlone() throws {
        let textView = try laidOut("# Heading\n\nBody text.\n", renderCaret: 12)
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertFalse(textView.normalizeFrozenBlockMarkupCaretIfNeeded())
        XCTAssertEqual(textView.selectedRange().location, 2)
    }

    func testCaretInsideBulletMarkerSnapsToContentStart() throws {
        let textView = try laidOut("- item\n", renderCaret: 5)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(textView.normalizeFrozenBlockMarkupCaretIfNeeded())
        XCTAssertEqual(textView.selectedRange().location, 2)
    }

    func testCaretInsideTaskMarkerSnapsToContentStart() throws {
        let textView = try laidOut("- [ ] todo\n", renderCaret: 8)
        textView.setSelectedRange(NSRange(location: 3, length: 0))
        XCTAssertTrue(textView.normalizeFrozenBlockMarkupCaretIfNeeded())
        XCTAssertEqual(textView.selectedRange().location, 6)
    }

    func testCaretInsideQuoteMarkerSnapsToContentStart() throws {
        let textView = try laidOut("> quote\n", renderCaret: 5)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(textView.normalizeFrozenBlockMarkupCaretIfNeeded())
        XCTAssertEqual(textView.selectedRange().location, 2)
    }

    func testSetextUnderlineCaretIsNotSnapped() throws {
        // A setext heading's markup is the underline BELOW the content; the
        // snap-to-run-end rule has no useful target there, so it is exempt.
        let source = "Title\n===\nBody\n"
        let textView = try laidOut(source, renderCaret: 12)
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        XCTAssertFalse(textView.normalizeFrozenBlockMarkupCaretIfNeeded())
    }

    func testRangeSelectionIsLeftAlone() throws {
        let textView = try laidOut("# Heading\n\nBody text.\n", renderCaret: 12)
        textView.setSelectedRange(NSRange(location: 0, length: 4))
        XCTAssertFalse(textView.normalizeFrozenBlockMarkupCaretIfNeeded())
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 4))
    }

    func testMoveLeftFromHeadingContentLandsOnPreviousLineEnd() throws {
        // "para\n# Head\n": left from the heading's content start must cross
        // the zero-width marker AND the newline in one press — stopping at the
        // marker's start would be snapped straight back by the normalizer.
        let source = "para\n# Head\n"
        let textView = try laidOut(source, renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        textView.moveLeft(nil)
        XCTAssertEqual(textView.selectedRange().location, 4, "caret lands at the previous line's end")
    }

    func testMoveLeftStillCrossesMarkerWithLiveSelectionNormalization() throws {
        // In the app the coordinator normalizes the caret on every selection
        // change. The arrow adjustment suppresses that normalization for its
        // intermediate positions; without the suppression the snap returns
        // the caret to its start and the key press is a no-op.
        let source = "para\n# Head\n"
        let textView = try laidOut(source, renderCaret: 0)
        observedTextView = textView
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(normalizeObservedSelection),
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )
        defer { NotificationCenter.default.removeObserver(self) }

        textView.setSelectedRange(NSRange(location: 7, length: 0))
        textView.moveLeft(nil)
        XCTAssertEqual(textView.selectedRange().location, 4, "the press crosses to the previous line's end")
    }

    private weak var observedTextView: MarkdownTextView?

    @objc private func normalizeObservedSelection() {
        observedTextView?.normalizeFrozenBlockMarkupCaretIfNeeded()
    }

    func testMoveRightIntoHeadingLandsOnContentStart() throws {
        let source = "para\n# Head\n"
        let textView = try laidOut(source, renderCaret: 0)
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        textView.moveRight(nil)
        XCTAssertEqual(textView.selectedRange().location, 7, "caret skips the newline and the concealed marker")
    }
}

/// Shift-arrow growth across a frozen marker run extends past the whole
/// run in one press; the per-character growth selected 0.01 pt characters
/// with no visible feedback, and typing then deleted the marker unseen.
final class MarkdownFrozenMarkupSelectionGrowthTests: XCTestCase {
    @MainActor
    func testShiftLeftFromHeadingContentSelectsPastTheMarkerInOnePress() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("# Head\n")
        container.applyMarkdownRendering(preservingSelection: true)
        let textView = container.textView

        // Caret before "H" (content start); one shift-left press.
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        textView.moveLeftAndModifySelection(nil)

        XCTAssertEqual(
            textView.selectedRange(), NSRange(location: 0, length: 2),
            "the selection endpoint steps past the frozen marker run in one press"
        )
    }

    @MainActor
    func testShiftRightTowardAMarkerSweepsTheWholeRun() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("para\n- item\n")
        container.applyMarkdownRendering(preservingSelection: true)
        let textView = container.textView

        // Caret at the end of "para" + newline boundary; grow into the
        // bullet line: the press that enters the marker covers all of it.
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        textView.moveRightAndModifySelection(nil)  // newline
        textView.moveRightAndModifySelection(nil)  // into "- "
        XCTAssertGreaterThanOrEqual(
            NSMaxRange(textView.selectedRange()), 7,
            "the endpoint does not rest inside the concealed marker: \(textView.selectedRange())"
        )
    }
}


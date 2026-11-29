import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Right-clicking with no selection selects the word under the cursor so the
/// context-menu writing commands act on it, except inside a table (which manages
/// its own caret).
@MainActor
final class MarkdownContextMenuWordSelectionTests: XCTestCase {
    private func editor(_ source: String) -> MarkdownTextView {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 700, height: 400)
        textView.textContainer?.size = NSSize(width: 660, height: 1_000_000)
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        return textView
    }

    func testSelectsWordUnderCursorWhenNothingSelected() {
        let source = "The quick brown fox."
        let textView = editor(source)
        let inQuick = (source as NSString).range(of: "quick").location + 2
        textView.setSelectedRange(NSRange(location: inQuick, length: 0))

        textView.selectWordForContextMenuIfNeeded(at: inQuick)
        let selected = (textView.string as NSString).substring(with: textView.selectedRange())
        XCTAssertEqual(selected, "quick")
    }

    func testKeepsExistingSelection() {
        let source = "The quick brown fox."
        let textView = editor(source)
        let range = (source as NSString).range(of: "quick brown")
        textView.setSelectedRange(range)

        textView.selectWordForContextMenuIfNeeded(at: range.location)
        XCTAssertEqual(textView.selectedRange(), range, "an existing selection is left untouched")
    }

    func testDoesNotSelectWordInsideTable() {
        let source = "Intro.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n"
        let textView = editor(source)
        let inCell = (source as NSString).range(of: "| A").location + 2
        textView.setSelectedRange(NSRange(location: inCell, length: 0))

        textView.selectWordForContextMenuIfNeeded(at: inCell)
        XCTAssertEqual(textView.selectedRange().length, 0, "table cells keep the zero-length caret for table commands")
    }
}

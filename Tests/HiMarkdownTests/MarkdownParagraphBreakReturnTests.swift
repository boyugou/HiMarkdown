import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Return in the rendered surface creates a paragraph break (a blank line) in a
/// plain paragraph or heading, so one press starts a new paragraph like a
/// WYSIWYG editor — while lists/blockquotes/code/math keep their own Return
/// handling and source mode stays literal.
@MainActor
final class MarkdownParagraphBreakReturnTests: XCTestCase {
    func testParagraphBreakReturnEditInsertsBlankLine() throws {
        let edit = try XCTUnwrap(MarkdownBlockEditor.paragraphBreakReturnEdit(
            text: "abc", selectedRange: NSRange(location: 3, length: 0)
        ))
        XCTAssertEqual(edit.replacementString, "\n\n")
        XCTAssertEqual(edit.replacementRange, NSRange(location: 3, length: 0))
        XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: 5, length: 0))
    }

    private func renderedEditor(_ source: String) -> MarkdownTextViewContainer {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.textView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        return editor.container
    }

    private func pressReturn(_ container: MarkdownTextViewContainer, at location: Int) -> Bool {
        container.textView.setSelectedRange(NSRange(location: location, length: 0))
        return container.handleReturnCommand(selectedRange: NSRange(location: location, length: 0))
    }

    func testReturnInParagraphCreatesParagraphBreak() {
        let container = renderedEditor("First paragraph.")
        XCTAssertTrue(pressReturn(container, at: 16))
        XCTAssertEqual(container.textView.string, "First paragraph.\n\n")
    }

    func testReturnAfterHeadingCreatesParagraphNotHeading() {
        let container = renderedEditor("# Title")
        XCTAssertTrue(pressReturn(container, at: 7))
        XCTAssertEqual(container.textView.string, "# Title\n\n")
    }

    func testReturnInListStillContinuesTheList() {
        let container = renderedEditor("- item")
        XCTAssertTrue(pressReturn(container, at: 6))
        // List continuation inserts a new marker, not a blank paragraph break.
        XCTAssertEqual(container.textView.string, "- item\n- ")
    }

    func testReturnInSourceModeDoesNotParagraphBreak() {
        let container = renderedEditor("First paragraph.")
        container.sourceCodeMode = true
        // The paragraph-break path must not fire in source mode; the caller then
        // falls back to the literal single newline.
        XCTAssertFalse(pressReturn(container, at: 16))
        XCTAssertEqual(container.textView.string, "First paragraph.", "no edit applied by the markdown return path")
    }

    func testReturnInsideCodeFenceDoesNotParagraphBreak() {
        // A fenced block emits both an inner paragraph for its content and a
        // wrapping fencedCodeBlock; the wrapping container must win so Return in
        // code stays a literal newline rather than a paragraph break.
        let container = renderedEditor("```\n123\n```")
        let caret = (container.textView.string as NSString).range(of: "123").location + 3
        XCTAssertFalse(pressReturn(container, at: caret),
                       "code-fence content must not expand to a paragraph break")
    }

    func testReturnInsideTableDoesNotParagraphBreak() {
        let container = renderedEditor("| A | B |\n| --- | --- |\n| 1 | 2 |")
        let caret = (container.textView.string as NSString).range(of: "1").location
        XCTAssertFalse(pressReturn(container, at: caret),
                       "a table row must not expand to a paragraph break")
    }

    func testReturnAfterPipeRowBeforeSeparatorDoesNotParagraphBreak() {
        // A header row typed before its separator exists is still a lone pipe
        // line that parses as a paragraph. The paragraph-break Return must not
        // fire — otherwise a blank line lands between the header and the
        // separator the user is about to type, and the table never forms.
        let container = renderedEditor("| Name | Score |")
        let caret = (container.textView.string as NSString).length
        XCTAssertFalse(pressReturn(container, at: caret),
                       "a pipe row keeps the default single newline so the table can form")
    }

    func testHandTypingAContiguousTableParsesAsATable() {
        // End-to-end: typing a header, separator, and data row each followed by a
        // single newline must leave contiguous rows that parse as a table rather
        // than blank-line-separated paragraphs.
        let container = renderedEditor("")
        let lines = ["| Name | Score |", "| --- | --- |", "| Alpha | 10 |"]
        for line in lines {
            let end = (container.textView.string as NSString).length
            container.textView.setSelectedRange(NSRange(location: end, length: 0))
            container.textView.insertText(line, replacementRange: NSRange(location: end, length: 0))
            let afterLine = (container.textView.string as NSString).length
            // When the markdown Return path declines (returns false), AppKit's
            // NSTextView inserts a plain single newline; mimic that fallback so
            // the simulation matches real typing.
            if !pressReturn(container, at: afterLine) {
                container.textView.insertText("\n", replacementRange: NSRange(location: afterLine, length: 0))
            }
        }
        XCTAssertFalse(container.textView.string.contains("\n\n"),
                       "rows stay contiguous with no blank-line paragraph breaks")
        let blocks = MarkdownParser().parse(container.textView.string).blocks
        let hasTableRows = blocks.contains {
            switch $0.kind { case .tableHeaderRow, .tableSeparatorRow, .tableDataRow: return true; default: return false }
        }
        XCTAssertTrue(hasTableRows, "the hand-typed rows parse as a table")
    }
}

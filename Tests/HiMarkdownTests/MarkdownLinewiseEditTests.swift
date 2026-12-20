import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLinewiseEditTests: XCTestCase {
    func testCopiesMiddleLineWithItsNewline() {
        XCTAssertEqual(MarkdownLinewiseEdit.lineCopyText(text: "A\nB\nC\n", cursorLocation: 2), "B\n")
    }

    func testCopiesLineWhenCaretMidLine() {
        // Caret anywhere on the line copies the whole line.
        XCTAssertEqual(MarkdownLinewiseEdit.lineCopyText(text: "alpha\nbeta\n", cursorLocation: 8), "beta\n")
    }

    func testLastUnterminatedLineGetsSynthesizedNewline() {
        // So a line-wise paste still inserts a complete line.
        XCTAssertEqual(MarkdownLinewiseEdit.lineCopyText(text: "A\nB", cursorLocation: 2), "B\n")
    }

    func testCaretAtDocumentEnd() {
        XCTAssertEqual(MarkdownLinewiseEdit.lineCopyText(text: "A\nB", cursorLocation: 3), "B\n")
    }

    func testPreservesCRLF() {
        XCTAssertEqual(MarkdownLinewiseEdit.lineCopyText(text: "A\r\nB\r\n", cursorLocation: 0), "A\r\n")
    }

    func testBlankLineCopiesItsNewline() {
        XCTAssertEqual(MarkdownLinewiseEdit.lineCopyText(text: "A\n\nB", cursorLocation: 2), "\n")
    }

    func testEmptyDocumentReturnsNil() {
        XCTAssertNil(MarkdownLinewiseEdit.lineCopyText(text: "", cursorLocation: 0))
    }

    // MARK: Line-wise cut composition

    //
    // The empty-selection `cut` override path is `lineCopyText` (clipboard) +
    // `MarkdownLineDeletionEdit.edit` (removal). These assert that composition
    // produces the right clipboard text AND the right remaining document for the
    // cases that matter — what launch-verify (crash-only) cannot check.

    private func lineCut(_ text: String, _ cursor: Int) -> (clipboard: String, remaining: String)? {
        let range = NSRange(location: cursor, length: 0)
        guard let clipboard = MarkdownLinewiseEdit.lineCopyText(text: text, cursorLocation: cursor),
              let edit = MarkdownLineDeletionEdit.edit(text: text, selectedRange: range) else { return nil }
        let ns = NSMutableString(string: text)
        ns.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return (clipboard, ns as String)
    }

    func testCutMiddleLine() {
        let result = lineCut("A\nB\nC\n", 2)
        XCTAssertEqual(result?.clipboard, "B\n")
        XCTAssertEqual(result?.remaining, "A\nC\n")
    }

    func testCutLastTerminatorlessLine() {
        // Clipboard gets a synthesized newline; removal also drops the preceding
        // newline so the document doesn't end with a dangling blank line.
        let result = lineCut("A\nB", 3)
        XCTAssertEqual(result?.clipboard, "B\n")
        XCTAssertEqual(result?.remaining, "A")
    }

    func testCutFirstLine() {
        let result = lineCut("A\nB\n", 0)
        XCTAssertEqual(result?.clipboard, "A\n")
        XCTAssertEqual(result?.remaining, "B\n")
    }

    func testCutBlankLine() {
        let result = lineCut("A\n\nB\n", 2)
        XCTAssertEqual(result?.clipboard, "\n")
        XCTAssertEqual(result?.remaining, "A\nB\n")
    }

    func testCutSingleLineDocument() {
        let result = lineCut("only", 2)
        XCTAssertEqual(result?.clipboard, "only\n")
        XCTAssertEqual(result?.remaining, "")
    }
}

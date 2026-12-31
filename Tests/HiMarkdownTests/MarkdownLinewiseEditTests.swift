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

    func testCutOfEmptyFinalLineOnlyRemovesItsOwnBreak() {
        for ending in ["\n", "\r\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"] {
            let before = "Intro" + ending + "待办 🗓️"
            let text = before + ending
            let result = lineCut(text, text.utf16.count)
            XCTAssertEqual(result?.clipboard, ending)
            XCTAssertEqual(result?.remaining, before)
            let previous = lineCut(text, before.utf16.count)
            XCTAssertEqual(previous?.clipboard, "待办 🗓️" + ending)
            XCTAssertEqual(previous?.remaining, "Intro" + ending)
        }
    }

    func testEmptyFinalLineCanBeDuplicatedAndMovedWithoutTakingItsNeighbor() throws {
        for ending in ["\n", "\r\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"] {
            let intro = "A" + ending
            let text = intro + "👩🏽‍💻" + ending
            let caret = NSRange(location: text.utf16.count, length: 0)
            let duplicate = try XCTUnwrap(MarkdownLineDuplicationEdit.edit(text: text, selectedRange: caret))
            XCTAssertEqual(duplicate.replacementRange, caret)
            XCTAssertEqual(duplicate.replacementString, ending)
            XCTAssertEqual(
                duplicate.selectedRangeAfterEdit,
                NSRange(location: caret.location + ending.utf16.count, length: 0)
            )
            XCTAssertNil(MarkdownLineMoveEdit.edit(text: text, selectedRange: caret, direction: .down))

            let up = try XCTUnwrap(MarkdownLineMoveEdit.edit(text: text, selectedRange: caret, direction: .up))
            let updated = (text as NSString).replacingCharacters(in: up.replacementRange, with: up.replacementString)
            XCTAssertEqual(updated, intro + ending + "👩🏽‍💻")
            XCTAssertEqual(up.selectedRangeAfterEdit, NSRange(location: intro.utf16.count, length: 0))
            let down = try XCTUnwrap(MarkdownLineMoveEdit.edit(
                text: updated, selectedRange: up.selectedRangeAfterEdit, direction: .down
            ))
            XCTAssertEqual(
                (updated as NSString).replacingCharacters(in: down.replacementRange, with: down.replacementString),
                text
            )
            XCTAssertEqual(down.selectedRangeAfterEdit, caret)
        }
    }

    func testSelectionEndingAtStartOfNextLineDoesNotTakeThatLine() throws {
        let source = "A\r\nB\r\nC"
        let range = NSRange(location: 0, length: 6)
        let duplicate = try XCTUnwrap(MarkdownLineDuplicationEdit.edit(text: source, selectedRange: range))
        let deletion = try XCTUnwrap(MarkdownLineDeletionEdit.edit(text: source, selectedRange: range))
        XCTAssertEqual(duplicate.replacementString, "A\r\nB\r\n")
        XCTAssertEqual(deletion.replacementRange, range)
    }

    func testMovingBlankLinesNeverFusesCRAndLFOrLeavesTheCaretInsideABreak() throws {
        for (source, caret, direction, expected, location) in [
            ("A\rB\n", 4, MarkdownLineMoveDirection.up, "A\r\r\nB", 2),
            ("A\rB\n", 2, .down, "A\r\r\nB", 4),
            ("\nB\rC", 0, .down, "B\r\n\nC", 3),
            ("A\rB\n\n", 0, .down, "B\nA\r\n\n", 2)
        ] {
            let edit = try XCTUnwrap(MarkdownLineMoveEdit.edit(
                text: source, selectedRange: NSRange(location: caret, length: 0), direction: direction
            ))
            let result = (source as NSString).replacingCharacters(
                in: edit.replacementRange,
                with: edit.replacementString
            )
            XCTAssertEqual(result, expected)
            XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: location, length: 0))
        }
        let cut = lineCut("A\rB\n\nC", 2)
        XCTAssertEqual(cut?.remaining, "A\r\r\nC")
        XCTAssertEqual(cut?.clipboard, "B\n")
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

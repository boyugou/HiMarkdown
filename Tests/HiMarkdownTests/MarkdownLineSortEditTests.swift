import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLineSortEditTests: XCTestCase {
    private func applied(_ text: String, _ edit: MarkdownBlockEdit?) -> String {
        guard let edit else {
            XCTFail("Expected a non-nil edit")
            return text
        }
        return (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    func testSortAscendingReordersSelectedLines() {
        let text = "banana\napple\ncherry"
        let edit = MarkdownLineSortEdit.edit(text: text, selectedRange: NSRange(location: 0, length: text.count))
        XCTAssertEqual(applied(text, edit), "apple\nbanana\ncherry")
    }

    func testSortSeparatesLinesWithMixedLineEndings() {
        // A block mixing CRLF and LF must split every line, not merge the
        // LF-terminated ones; the sorted block rejoins with the dominant CRLF.
        let text = "banana\r\napple\ncherry"
        let edit = MarkdownLineSortEdit.edit(
            text: text,
            selectedRange: NSRange(location: 0, length: (text as NSString).length)
        )
        XCTAssertEqual(applied(text, edit), "apple\r\nbanana\r\ncherry")
    }

    func testSortPreservesAControlCharacterInteriorToALine() {
        // A vertical tab is interior line content for the editor's CR/LF/CRLF
        // line model, not a line break. Sorting reorders whole lines and must
        // not tear the VT out — splitting on `\.isNewline` would scatter
        // "zebra<VT>x" across two fragments and replace the VT with a newline.
        let text = "zebra\u{000B}x\napple\n"
        let edit = MarkdownLineSortEdit.edit(
            text: text,
            selectedRange: NSRange(location: 0, length: (text as NSString).length)
        )
        XCTAssertEqual(applied(text, edit), "apple\nzebra\u{000B}x\n")
    }

    func testSortDescendingReversesOrder() {
        let text = "banana\napple\ncherry"
        let edit = MarkdownLineSortEdit.edit(
            text: text,
            selectedRange: NSRange(location: 0, length: text.count),
            ascending: false
        )
        XCTAssertEqual(applied(text, edit), "cherry\nbanana\napple")
    }

    func testSortPreservesTrailingNewline() {
        let text = "banana\napple\ncherry\n"
        let edit = MarkdownLineSortEdit.edit(text: text, selectedRange: NSRange(location: 0, length: text.count))
        XCTAssertEqual(applied(text, edit), "apple\nbanana\ncherry\n")
    }

    func testSortSelectionAfterEditExcludesTrailingNewline() {
        let text = "banana\napple\ncherry\n"
        let edit = MarkdownLineSortEdit.edit(text: text, selectedRange: NSRange(location: 0, length: text.count))
        XCTAssertEqual(edit?.selectedRangeAfterEdit, NSRange(location: 0, length: "apple\nbanana\ncherry".count))
    }

    func testSortExpandsPartialSelectionToWholeLines() {
        let text = "x\nbanana\napple\ncherry\nz"
        // Partial selection touching the middle three lines.
        let edit = MarkdownLineSortEdit.edit(
            text: text,
            selectedRange: NSRange(location: 3, length: 13)
        )
        XCTAssertEqual(applied(text, edit), "x\napple\nbanana\ncherry\nz")
    }

    func testSortIsCaseInsensitive() {
        let text = "Banana\napple\nCherry"
        let edit = MarkdownLineSortEdit.edit(text: text, selectedRange: NSRange(location: 0, length: text.count))
        XCTAssertEqual(applied(text, edit), "apple\nBanana\nCherry")
    }

    func testAlreadySortedTextReturnsNil() {
        let text = "apple\nbanana\ncherry"
        XCTAssertNil(MarkdownLineSortEdit.edit(text: text, selectedRange: NSRange(location: 0, length: text.count)))
    }

    func testSingleLineSelectionReturnsNil() {
        XCTAssertNil(MarkdownLineSortEdit.edit(text: "alone", selectedRange: NSRange(location: 0, length: 5)))
    }

    func testSortsListItemsAlphabetically() {
        let text = "- charlie\n- alpha\n- bravo"
        let edit = MarkdownLineSortEdit.edit(text: text, selectedRange: NSRange(location: 0, length: text.count))
        XCTAssertEqual(applied(text, edit), "- alpha\n- bravo\n- charlie")
    }
}

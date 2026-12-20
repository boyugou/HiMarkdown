import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownMathInlineFormatEditTests: XCTestCase {
    private func applied(_ text: String, _ range: NSRange, _ style: MarkdownInlineStyle) -> String? {
        guard let edit = MarkdownMathInlineFormatEdit.edit(text: text, selectedRange: range, style: style)
        else { return nil }
        return (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    func testBoldWrapsSelectionInMathbf() {
        // Selection "x" in "$x+1$" (index 1, length 1) → \mathbf{x}.
        let result = applied("$x+1$", NSRange(location: 1, length: 1), .strong)
        XCTAssertEqual(result, "$\\mathbf{x}+1$")
    }

    func testItalicWrapsSelectionInMathit() {
        let result = applied("$x+1$", NSRange(location: 1, length: 1), .emphasis)
        XCTAssertEqual(result, "$\\mathit{x}+1$")
    }

    func testBoldTogglesOffWhenSelectionIsAlreadyWrapped() {
        // Selecting the whole "\mathbf{x}" toggles it back to "x".
        let text = "$\\mathbf{x}+1$"
        let range = (text as NSString).range(of: "\\mathbf{x}")
        XCTAssertEqual(applied(text, range, .strong), "$x+1$")
    }

    func testEmptySelectionInsertsEmptyWrapperWithCaretInside() {
        let edit = MarkdownMathInlineFormatEdit.edit(
            text: "$$",
            selectedRange: NSRange(location: 1, length: 0),
            style: .strong
        )
        let unwrapped = try? XCTUnwrap(edit)
        XCTAssertEqual(unwrapped?.replacementString, "\\mathbf{}")
        // Caret lands between the braces (after `\mathbf{`).
        XCTAssertEqual(
            unwrapped?.selectedRangeAfterEdit,
            NSRange(location: 1 + ("\\mathbf{" as NSString).length, length: 0)
        )
    }

    func testUnderlineWrapsSelectionInUnderline() {
        let text = "$x+1$"
        let result = MarkdownMathInlineFormatEdit.underlineEdit(
            text: text,
            selectedRange: NSRange(location: 1, length: 1)
        )
        .map { (text as NSString).replacingCharacters(in: $0.replacementRange, with: $0.replacementString) }
        XCTAssertEqual(result, "$\\underline{x}+1$")
    }

    func testUnderlineTogglesOff() {
        let text = "$\\underline{x}$"
        let range = (text as NSString).range(of: "\\underline{x}")
        let result = MarkdownMathInlineFormatEdit.underlineEdit(text: text, selectedRange: range)
            .map { (text as NSString).replacingCharacters(in: $0.replacementRange, with: $0.replacementString) }
        XCTAssertEqual(result, "$x$")
    }

    func testStrikethroughWrapsSelectionInCancel() {
        let result = applied("$x+1$", NSRange(location: 1, length: 1), .strikethrough)
        XCTAssertEqual(result, "$\\cancel{x}+1$")
    }

    func testStylesWithoutMathEquivalentReturnNil() {
        for style in [MarkdownInlineStyle.code, .highlight, .inlineMath] {
            XCTAssertNil(MarkdownMathInlineFormatEdit.edit(
                text: "$x$",
                selectedRange: NSRange(location: 1, length: 1),
                style: style
            ))
        }
    }
}

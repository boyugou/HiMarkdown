import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Backspace at the start of a prose paragraph that follows another prose
/// paragraph across a blank line is the inverse of the paragraph-break Return
/// (`MarkdownBlockEditor.paragraphBreakReturnEdit`, which inserts `\n\n`): one
/// press collapses the separator and merges the paragraphs, where default
/// per-character deletion would take two.
final class MarkdownParagraphMergeTests: XCTestCase {
    private let parser = MarkdownParser()

    private func edit(_ source: String, caret: Int) -> MarkdownBlockEdit? {
        MarkdownParagraphMerge.backwardDeletionEdit(
            blocks: parser.parse(source).blocks,
            source: source,
            caretLocation: caret
        )
    }

    /// Applies the produced edit to the source so a test can assert the merged
    /// text directly.
    private func applied(_ source: String, caret: Int) -> (text: String, caret: Int)? {
        guard let edit = edit(source, caret: caret) else { return nil }
        let ns = NSMutableString(string: source)
        ns.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return (ns as String, edit.selectedRangeAfterEdit.location)
    }

    private func forwardEdit(_ source: String, caret: Int) -> MarkdownBlockEdit? {
        MarkdownParagraphMerge.forwardDeletionEdit(
            blocks: parser.parse(source).blocks,
            source: source,
            caretLocation: caret
        )
    }

    func testForwardDeleteAtParagraphEndCollapsesSeparator() {
        // "Para one.|\n\nPara two." — caret 9, fn-delete merges in one press.
        let source = "Para one.\n\nPara two."
        let edit = forwardEdit(source, caret: 9)
        XCTAssertEqual(edit?.replacementRange, NSRange(location: 9, length: 2))
        XCTAssertEqual(edit?.replacementString, "")
        XCTAssertEqual(edit?.selectedRangeAfterEdit, NSRange(location: 9, length: 0))
    }

    func testForwardDeleteDeclinesAtSoftBreak() {
        // A single newline is a soft break; default per-character delete.
        XCTAssertNil(forwardEdit("Para one.\nPara two.", caret: 9))
    }

    func testForwardDeleteDeclinesBeforeAHeading() {
        XCTAssertNil(forwardEdit("Para one.\n\n# Head", caret: 9))
    }

    func testForwardDeleteDeclinesMidLineAndOnBlankLine() {
        XCTAssertNil(forwardEdit("Para one.\n\nPara two.", caret: 4))
        XCTAssertNil(forwardEdit("Para one.\n\n\nPara two.", caret: 10))
    }

    func testMergesParagraphIntoPreviousAcrossBlankLine() {
        // "Para one.\n\nPara two." — caret at the start of "Para two." (index 11).
        let result = applied("Para one.\n\nPara two.", caret: 11)
        XCTAssertEqual(result?.text, "Para one.Para two.")
        XCTAssertEqual(result?.caret, 9)
    }

    func testMergeCollapsesMultipleBlankLines() {
        // Two blank lines between the paragraphs collapse in one press.
        let result = applied("Para one.\n\n\nPara two.", caret: 12)
        XCTAssertEqual(result?.text, "Para one.Para two.")
        XCTAssertEqual(result?.caret, 9)
    }

    func testMergePreservesCRLFNeighboringText() {
        let source = "Para one.\r\n\r\nPara two."
        let caret = (source as NSString).range(of: "Para two.").location
        let result = applied(source, caret: caret)
        XCTAssertEqual(result?.text, "Para one.Para two.")
        XCTAssertEqual(result?.caret, 9)
    }

    func testNoMergeMidParagraph() {
        // Caret one character into the second paragraph: default deletion, no merge.
        XCTAssertNil(edit("Para one.\n\nPara two.", caret: 12))
    }

    func testNoMergeAtDocumentStart() {
        XCTAssertNil(edit("Para one.\n\nPara two.", caret: 0))
    }

    func testNoMergeForFirstParagraphAfterLeadingBlankLines() {
        // Leading blank lines above the only paragraph: no prior paragraph to
        // merge into, so the caret-at-start Backspace stays default.
        let source = "\n\nPara one."
        let caret = (source as NSString).range(of: "Para one.").location
        XCTAssertNil(edit(source, caret: caret))
    }

    func testNoMergeWhenPreviousBlockIsHeading() {
        let source = "# Heading\n\nBody text."
        let caret = (source as NSString).range(of: "Body text.").location
        XCTAssertNil(edit(source, caret: caret))
    }

    func testNoMergeWhenPreviousBlockIsListItem() {
        let source = "- Item one\n\nBody text."
        let caret = (source as NSString).range(of: "Body text.").location
        XCTAssertNil(edit(source, caret: caret))
    }

    func testNoMergeWhenPreviousBlockIsBlockquote() {
        let source = "> Quoted line\n\nBody text."
        let caret = (source as NSString).range(of: "Body text.").location
        XCTAssertNil(edit(source, caret: caret))
    }

    func testNoMergeForParagraphAfterFencedCode() {
        let source = "```\ncode\n```\n\nBody text."
        let caret = (source as NSString).range(of: "Body text.").location
        XCTAssertNil(edit(source, caret: caret))
    }

    func testNoMergeInsideFencedCode() {
        // A blank line inside a fenced block is literal code, not a paragraph
        // separator; the second code line must not merge into the first.
        let source = "```\nfirst\n\nsecond\n```"
        let caret = (source as NSString).range(of: "second").location
        XCTAssertNil(edit(source, caret: caret))
    }

    func testNoMergeWhenParagraphsAreSeparatedByOnlyOneNewline() {
        // A single newline is a soft break inside one paragraph — there is no
        // separate prior paragraph block, so nothing to merge.
        XCTAssertNil(edit("Line one\nLine two", caret: 9))
    }
}

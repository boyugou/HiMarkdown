import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Deleting the line break between two lines joins their displayed text, whatever
/// markers and blank lines the source has between them.
final class MarkdownLineJoinTests: XCTestCase {
    private let parser = MarkdownParser()

    private func edit(_ source: String, caret: Int) -> MarkdownBlockEdit? {
        MarkdownLineJoin.backwardDeletionEdit(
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
        MarkdownLineJoin.forwardDeletionEdit(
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

    /// The caret stands at `^`.
    private func joined(_ marked: String, forward: Bool, onlyAcrossMarkup: Bool = false) -> String? {
        let caret = (marked as NSString).range(of: "^").location
        let source = marked.replacingOccurrences(of: "^", with: "")
        let edit = forward
            ? MarkdownLineJoin.forwardDeletionEdit(
                blocks: parser.parse(source).blocks, source: source, caretLocation: caret,
                onlyAcrossMarkup: onlyAcrossMarkup
            )
            : MarkdownLineJoin.backwardDeletionEdit(
                blocks: parser.parse(source).blocks, source: source, caretLocation: caret
            )
        guard let edit else { return nil }
        let result = NSMutableString(string: source)
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        result.insert("^", at: edit.selectedRangeAfterEdit.location)
        return result as String
    }

    func testForwardDeletionRemovesTheMarkerOfTheNextLine() {
        for (before, after) in [
            ("- a^\n- b", "- a^b"), ("- a^\n\n- b", "- a^b"), ("1. a^\n2. b", "1. a^b"),
            ("- [ ] a^\n- [x] b", "- [ ] a^b"), ("- a^\n1. b", "- a^b"), ("* a^\n-   b", "* a^b"),
            ("> a^\n> b", "> a^b"), ("> a^\n>\n> b", "> a^b"), ("> - a^\n> - b", "> - a^b"), ("> a^\n> > b", "> a^b"),
            ("> [!NOTE]\n> a^\n> b", "> [!NOTE]\n> a^b"),
            ("a^\n# H", "a^H"), ("a^\n\n## H", "a^H"), ("# H^\n\nb", "# H^b"), (
                "a^\n\nTitle\n=====\n\nb",
                "a^Title\n\nb"
            ),
            ("a^\n\n- b", "a^b"), ("a^\n\n> b", "a^b"), ("- a^\n\nb", "- a^b"), ("- a^\n  b", "- a^b"),
            ("> a^\n\nb", "> a^b"), ("- a^\r\n- b\r\n- c", "- a^b\r\n- c"),
            // The second line can be empty, and so can the first.
            ("- a^\n- \n- b", "- a^\n- b"), ("- ^\n- b", "- ^b"), ("-^\n- b", "- ^b"), ("#^\n\nb", "# ^b")
        ] {
            XCTAssertEqual(joined(before, forward: true), after, before)
        }
    }

    func testBackspaceJoinsAParagraphToTheBlockAbove() {
        for (before, after) in [
            ("# H\n\n^b", "# H^b"), ("- a\n\n^b", "- a^b"), ("- a\n\n  ^b", "- a^b"), ("1. a\n\n\n^b", "1. a^b"),
            ("> a\n\n^b", "> a^b"), ("> [!NOTE]\n> a\n\n^b", "> [!NOTE]\n> a^b"), ("- \n\n^b", "- ^b")
        ] {
            XCTAssertEqual(joined(before, forward: false), after, before)
        }
        // A marker in front of the caret is removed before lines are joined.
        for before in ["- a\n- ^b", "> a\n> ^b", "a\n\n# ^H"] {
            XCTAssertNil(joined(before, forward: false), before)
        }
    }

    func testWhatIsInsideTheSecondItemMovesWithItsText() {
        for (before, after) in [
            ("- a^\n  - b\n    - c\n- d", "- a^b\n  - c\n- d"),
            ("- a^\n    - b\n        - c", "- a^b\n    - c"),
            ("- a^\n1. b\n   more\n\n   - c", "- a^b\n  more\n\n  - c"),
            ("- x\n  - a^\n- b\n  - c", "- x\n  - a^b\n    - c"),
            ("a^\n\n- b\n  - c\n- d", "a^b\n\n- c\n- d"),
            // `2.` could not start a list directly below a paragraph.
            ("a^\n\n1. b\n2. c", "a^b\n\n2. c"), ("a^\n1. b\n2. c", "a^b\n\n2. c"), ("a^\n- b\n- c", "a^b\n- c"),
            ("a^\n\n> b\n> c", "a^b\n\n> c")
        ] {
            XCTAssertEqual(joined(before, forward: true), after, before)
        }
    }

    func testSourceTextAndDrawnBlocksAreNotJoined() {
        for before in [
            "```\na^\n- b\n```", "> ```\n> a^\n> - b\n> ```", "a^\n\n```\nb\n```", "a^\n\n| a |\n| - |", "a^\n\n---",
            "a^\n\n<div>\nb\n</div>", "a^\n\n> [!NOTE]\n> b", "> [!NOTE]^\n> b", "a^\n\n$$\nb\n$$", "a^\n\n[^1]: b",
            "---\na: 1^\nb: 2\n---", "Title^\n===\n\nb", "a^", "a^\n\n", "a^\n\n    code"
        ] {
            XCTAssertNil(joined(before, forward: true), before)
        }
    }

    func testTheTitleOfACalloutIsProtected() {
        for (marked, expected) in [
            ("> [!NOTE]^\n> b", true), ("a^\n\n> [!NOTE]\n> b", true), ("> a^\n\n> [!TIP]\n> b", true),
            ("> [!NOTE]\n> a^\n> b", false), ("a^\n\n> b", false), ("a^b\n\n> [!NOTE]\n> b", false),
            ("a\n^\n> [!NOTE]\n> b", false)
        ] {
            let source = marked.replacingOccurrences(of: "^", with: "")
            XCTAssertEqual(MarkdownLineJoin.protectsCalloutTitle(
                blocks: parser.parse(source).blocks, source: source,
                caretLocation: (marked as NSString).range(of: "^").location
            ), expected, marked)
        }
    }

    func testWordDeletionJoinsLinesOnlyAcrossAMarker() {
        XCTAssertEqual(joined("- a^\n- b", forward: true, onlyAcrossMarkup: true), "- a^b")
        XCTAssertNil(joined("- a^\n\nb", forward: true, onlyAcrossMarkup: true))
        XCTAssertNil(joined("a^\n\nb", forward: true, onlyAcrossMarkup: true))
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

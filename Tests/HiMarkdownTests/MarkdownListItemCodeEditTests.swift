import XCTest
@testable import EditorKit
@testable import MarkdownCore

/// Editing in a list item that starts with a code fence, as in `- ```swift`. A caret or a selection
/// is written as `^` in the documents.
final class MarkdownListItemCodeEditTests: XCTestCase {
    // MARK: - Return

    func testSelectionEndingBetweenCRAndLFDoesNotProduceANegativeLineRemainder() {
        let source = "- ~~~\r\n\r\n不"
        let halfBreak = NSRange(location: 7, length: 1)
        XCTAssertNil(MarkdownBlockEditor.returnEdit(text: source, selectedRange: halfBreak))
        XCTAssertNil(MarkdownBlockEditor.hardLineBreakEdit(text: source, selectedRange: halfBreak))
        XCTAssertNil(MarkdownListItemCode.pasted("a\nb", over: halfBreak, in: source as NSString))

        let closed = "- ~~~\r\n  a\r\n  b\r\n  ~~~"
        let half = NSRange(location: 9, length: 2)
        let paste = MarkdownFencedCodePaste.plan(
            in: closed as NSString, blocks: MarkdownParser().parse(closed).blocks,
            replacementsInSourceOrder: [(half, "x\ny")]
        )
        XCTAssertEqual(paste.contents.map(\.replacement), ["x\ny"])
        XCTAssertTrue(paste.boundaries.isEmpty)
        assertReturn("- ~~~\r\n  one^\r\n  ~~~", gives: "- ~~~\r\n  one\r\n  ^\r\n  ~~~")
    }

    func testCodeEditingRequiresWholeCharactersAtBothEndsOfASelection() {
        for character in ["\r\n", "e\u{301}", "👩🏽‍💻", "🐈", "🇫🇷"] {
            let prefix = "- ~~~\r\n  x"
            let source = prefix + character + "  y\r\n  ~~~"
            let text = source as NSString
            let start = prefix.utf16.count
            for offset in (start + 1)..<(start + character.utf16.count) {
                for range in [
                    NSRange(location: offset, length: 0), NSRange(location: offset, length: 1),
                    NSRange(location: start, length: offset - start)
                ] {
                    XCTAssertNil(MarkdownBlockEditor.returnEdit(text: source, selectedRange: range))
                    XCTAssertNil(MarkdownBlockEditor.hardLineBreakEdit(text: source, selectedRange: range))
                    XCTAssertNil(MarkdownListItemCode.missingIndentation(before: range, typing: "x", in: text))
                    XCTAssertNil(MarkdownListItemCode.pasted("a\nb", over: range, in: text))
                    XCTAssertNil(MarkdownListItemCode.deletionEdit(of: range, caret: offset, in: text))
                }
            }
            let whole = NSRange(location: start, length: character.utf16.count)
            XCTAssertTrue(MarkdownBlockEditor.isValidSelectionRange(whole, in: text))
            XCTAssertNotNil(MarkdownListItemCode.pasted("z", over: whole, in: text))
        }
    }

    func testReturnBehindTheOpeningFenceAddsTheClosingFenceInTheItem() {
        assertReturn("- ```^", gives: "- ```\n  ^\n  ```")
        assertReturn("10. ~~~~js^\n11. next", gives: "10. ~~~~js\n    ^\n    ~~~~\n11. next")
        // Fences below an item that are indented as far as its text.
        assertReturn("1. a\n   ```^", gives: "1. a\n   ```\n   ^\n   ```")
        assertReturn("1. a\n\n    ```^\n2. b", gives: "1. a\n\n    ```\n    ^\n    ```\n2. b")
    }

    func testReturnBehindAFenceThatIsClosedStartsALineOfCode() {
        assertReturn("- ```^\n  a\n  ```\n- b", gives: "- ```\n  ^\n  a\n  ```\n- b")
        // The fence of the next item does not close this one.
        assertReturn("- ```^\n- ```\n  a\n  ```", gives: "- ```\n  ^\n  ```\n- ```\n  a\n  ```")
    }

    func testReturnInCodeKeepsTheIndentation() {
        assertReturn("- ```\n  if a {^\n  ```", gives: "- ```\n  if a {\n  ^\n  ```")
        assertReturn("- ```\n      a^b\n  ```", gives: "- ```\n      a\n      ^b\n  ```")
        assertReturn("- ```\n  - a^\n  ```", gives: "- ```\n  - a\n  ^\n  ```")
        assertReturn("- ```\n ^   a\n  ```", gives: "- ```\n \n ^   a\n  ```")
        assertReturn("- ```\n ^ a\n  ```", gives: "- ```\n \n ^ a\n  ```")
        assertReturn("- ```\n  a^b\n ^ c\n  ```", gives: "- ```\n  a\n ^ c\n  ```")
    }

    func testReturnOnAnEmptyLastLineOfCodeStartsTheNextItem() {
        assertReturn("- ```\n  a\n  ^\n  ```", gives: "- ```\n  a\n  \n  ```\n- ^")
        assertReturn("1. ```\n   a\n   ^\n   ```\n2. b", gives: "1. ```\n   a\n   \n   ```\n2. ^\n2. b")
        assertReturn("- ```\n  a\n  ^", gives: "- ```\n  a\n  ```\n- ^")
        assertReturn("- ```\n  a\n^\n- b", gives: "- ```\n  a\n\n  ```\n- ^\n- b")
        // The item goes on below the code.
        assertReturn("- ```\n  a\n  ^\n  ```\n  text", gives: "- ```\n  a\n  \n  ```\n^  text")
    }

    func testReturnBehindTheClosingFenceStartsTheNextItem() {
        assertReturn("- ```\n  a\n  ```^", gives: "- ```\n  a\n  ```\n- ^")
        assertReturn("3) ```\n   a\n   ```^\n\ntext", gives: "3) ```\n   a\n   ```\n4) ^\n\ntext")
        XCTAssertNil(returned("- ```\n  a\n  ```^\n  text"))
        XCTAssertNil(returned("```\na\n```^"))
    }

    // MARK: - Typing, deleting and pasting

    func testTypedTextGetsTheIndentationOfTheItem() {
        assertMissingIndentation("- ```\n^\n  ```", "  ")
        assertMissingIndentation("- ```\n  a\n\n ^\n  ```", " ")
        assertMissingIndentation("10. ```\n    a\n^\n    ```", "    ")
        assertMissingIndentation("- ```\n^  a^\n  ```", "  ")
        for source in ["- ```\n  ^\n  ```", "- ```\n  a^\n  ```", "```\n^\n```", "- a\n^", "- ```\n  a\n  ```\n^",
                       "- a\n  ```\n^\n  ```"] {
            assertMissingIndentation(source, nil)
        }
    }

    func testLeadingCombiningMarkDoesNotTakeTheLastIndentationSpaceWithIt() {
        let (text, caret) = marked("- ~~~\n^\n  ~~~")
        let prefix = MarkdownListItemCode.missingIndentation(before: caret, typing: "\u{301}", in: text as NSString)
        XCTAssertEqual(prefix, "  ")
    }

    func testDeletingAtTheStartOfALineJoinsItToTheLineAbove() {
        assertDeletion("- ```\n  a\n ^ ^b\n  ```", gives: "- ```\n  a^b\n  ```")
        assertDeletion("- ```\n  a\n\n ^ ^b\n  ```", gives: "- ```\n  a\n  ^b\n  ```")
        assertDeletion("- ```\n  a\n ^ ^\n  ```", gives: "- ```\n  a^\n  ```")
        // Nothing happens to the first line, and further indentation belongs to the code.
        assertDeletion("- ```\n ^ ^a\n  ```", gives: "- ```\n  ^a\n  ```")
        assertDeletion("- ```\n  a\n   ^ ^b\n  ```", gives: nil)
        assertDeletion("- ```\n  a\n  ```\n ^ ^b", gives: nil)
    }

    func testDeletingALineBreakTakesTheIndentationWithIt() {
        assertDeletion("- ```\n  a^\n^  b\n  ```", gives: "- ```\n  a^b\n  ```")
        assertDeletion("- ```\n  a^\n^    b\n  ```", gives: "- ```\n  a^  b\n  ```")
        assertDeletion("- ```\n^  a\n  b^c\n  ```", gives: "- ```\n  ^c\n  ```")
        assertDeletion("- ```\n^  a^b\n  ```", gives: "- ```\n  ^b\n  ```")
        assertDeletion("- a^\n^  b", gives: nil)
        // Below the closing fence there is no code.
        assertDeletion("- ```\n  a^\n  ```\nt^ext", gives: nil)
    }

    func testPastedLinesStayInTheItem() {
        assertPaste("x\n  y\n\nz", at: "- ```\n  ^\n  ```", gives: "- ```\n  x\n    y\n\n  z^\n  ```")
        assertPaste("x\n", at: "- ```\n  ^a\n  ```", gives: "- ```\n  x\n  ^a\n  ```")
        assertPaste("x", at: "- ```\n^\n  ```", gives: "- ```\n  x^\n  ```")
        XCTAssertNil(MarkdownListItemCode.pasted("x", over: NSRange(location: 5, length: 0), in: "```\n\n```"))

        let source = "- ```\n  a\n  ```" as NSString
        let plan = MarkdownFencedCodePaste.plan(
            in: source, blocks: MarkdownParser().parse(source as String).blocks,
            replacementsInSourceOrder: [(NSRange(location: 9, length: 0), "\n```\nb")]
        )
        XCTAssertEqual(plan.contents.map(\.replacement), ["\n  ```\n  b"])
        XCTAssertEqual(plan.boundaries.map(\.replacement), ["````", "````"], "The pasted fence must not close the code")
        XCTAssertEqual(plan.boundaries.map(\.range.location), [2, 12])
    }

    // MARK: - Commands

    func testCodeBlockCommandTurnsTheCodeIntoTheTextOfTheItem() throws {
        let (source, selection) = marked("- ```\n^  a\n  b^\n  ```\n- c")
        let edit = try XCTUnwrap(MarkdownBlockEditor.fencedCodeEdit(text: source, selectedRange: selection))
        XCTAssertEqual(applying(edit, to: source), "- ^a\n  b^\n- c")
    }

    func testOutdentingCodeStopsAtTheItem() throws {
        let (source, selection) = marked("- ```\n   ^a\n  ```")
        let edit = try XCTUnwrap(
            MarkdownCodeBlockIndentEdit.edit(text: source, selectedRange: selection, direction: .outdent)
        )
        XCTAssertEqual(applying(edit, to: source), "- ```\n  ^a\n  ```")
        let (flush, caret) = marked("- ```\n  ^a\n  ```")
        XCTAssertNil(MarkdownCodeBlockIndentEdit.edit(text: flush, selectedRange: caret, direction: .outdent))
    }

    func testALineMovesPastTheWholeCodeOfAnItem() throws {
        let (source, selection) = marked("- ```\n  a\n  ```\n- ^b")
        let up = try XCTUnwrap(MarkdownLineMoveEdit.edit(text: source, selectedRange: selection, direction: .up))
        XCTAssertEqual(applying(up, to: source), "- ^b\n- ```\n  a\n  ```")
        let (moved, caret) = marked("- ^b\n- ```\n  a\n\n  c\n  ```\ntext")
        let down = try XCTUnwrap(MarkdownLineMoveEdit.edit(text: moved, selectedRange: caret, direction: .down))
        XCTAssertEqual(applying(down, to: moved), "- ```\n  a\n\n  c\n  ```\n- ^b\ntext")
        // A line of the code moves within it.
        let (code, line) = marked("- ```\n  a\n  ^b\n  ```")
        let within = try XCTUnwrap(MarkdownLineMoveEdit.edit(text: code, selectedRange: line, direction: .up))
        XCTAssertEqual(applying(within, to: code), "- ```\n  ^b\n  a\n  ```")
    }

    func testItemsBelowCodeKeepCounting() throws {
        let source = "1. ```\n   a\n   ```\n1. b\n7. ```\n   c\n   ```\n7. d"
        let result = try XCTUnwrap(MarkdownOrderedListRenumber.renumber(
            text: source as NSString, blocks: MarkdownParser().parse(source).blocks, caret: 0
        ))
        XCTAssertEqual(result.replacements.map(\.replacement), ["2", "3", "4"])
    }

    func testCopiedCodeHasNoIndentationOfTheItem() {
        XCTAssertEqual(
            MarkdownCodeBlockExtractor.codeBlockContent(text: "1. ```\n   a\n     b\n   ```", cursorLocation: 10),
            "a\n  b"
        )
    }

    func testHeadingsInTheCodeAreNotInTheOutline() {
        let source = "- ```sh\n  # comment\n  ```\n\n# Title\n\n1. a\n\n    ```\n    # more\n    ```\n\n## End"
        XCTAssertEqual(MarkdownOutline.items(for: source).map(\.title), ["Title", "End"])
    }

    func testTheLanguageOfTheFenceIsFound() throws {
        let (source, caret) = marked("- ```sw^\n  a\n  ```")
        let context = CodeFenceLanguageCompletion.infoStringContext(in: source, caretLocation: caret.location)
        XCTAssertEqual(context?.prefix, "sw")
        let edit = try XCTUnwrap(MarkdownBlockEditor.setFencedCodeLanguageEdit(
            text: source, openingFenceLineLocation: 2, language: "swift"
        ))
        XCTAssertEqual(applying(edit, to: source), "- ```swift^\n  a\n  ```")
        XCTAssertNil(CodeFenceLanguageCompletion.infoStringContext(in: source, caretLocation: source.utf16.count))
    }

    func testBackticksBehindAMarkerAreTypedAsAFence() {
        for (source, delimiter) in [("- ^", "`"), ("1. `^", "`"), ("- ``^", "`"), ("- ```\n  ^\n  ```", "`")] {
            let (text, caret) = marked(source)
            XCTAssertNil(
                MarkdownPairedDelimiterTyping.plan(
                    text: text, selectedRange: caret, delimiter: delimiter, emphasisPair: nil
                )?.edit, source
            )
        }
    }

    // MARK: - Helpers

    private func marked(_ text: String) -> (source: String, selection: NSRange) {
        let parts = text.components(separatedBy: "^")
        let start = parts[0].utf16.count
        return (parts.joined(), NSRange(location: start, length: parts.count > 2 ? parts[1].utf16.count : 0))
    }

    private func applying(_ edit: MarkdownBlockEdit, to source: String) -> String {
        let result = NSMutableString(string: source)
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        let selection = edit.selectedRangeAfterEdit
        if selection.length > 0 { result.insert("^", at: NSMaxRange(selection)) }
        result.insert("^", at: selection.location)
        return result as String
    }

    private func returned(_ text: String) -> String? {
        let (source, selection) = marked(text)
        return MarkdownBlockEditor.returnEdit(text: source, selectedRange: selection).map { applying($0, to: source) }
    }

    private func assertReturn(_ text: String, gives expected: String, line: UInt = #line) {
        XCTAssertEqual(returned(text), expected, line: line)
    }

    private func assertMissingIndentation(_ text: String, _ expected: String?, line: UInt = #line) {
        let (source, selection) = marked(text)
        XCTAssertEqual(
            MarkdownListItemCode.missingIndentation(before: selection, typing: "x", in: source as NSString),
            expected, text.debugDescription, line: line
        )
    }

    /// Deletes the marked text with the caret behind it.
    private func assertDeletion(_ text: String, gives expected: String?, line: UInt = #line) {
        let (source, range) = marked(text)
        let edit = MarkdownListItemCode.deletionEdit(of: range, caret: NSMaxRange(range), in: source as NSString)
        XCTAssertEqual(edit.map { applying($0, to: source) }, expected, text.debugDescription, line: line)
    }

    private func assertPaste(_ pasted: String, at text: String, gives expected: String, line: UInt = #line) {
        let (source, range) = marked(text)
        guard let written = MarkdownListItemCode.pasted(pasted, over: range, in: source as NSString) else {
            return XCTFail("The place is not in code", line: line)
        }
        let edit = MarkdownBlockEdit(
            replacementRange: range, replacementString: written,
            selectedRangeAfterEdit: NSRange(location: range.location + written.utf16.count, length: 0)
        )
        XCTAssertEqual(applying(edit, to: source), expected, line: line)
    }
}

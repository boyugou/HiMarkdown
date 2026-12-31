import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown block editing: code and math blocks")
struct MarkdownBlockFenceEditTests {
    @Test("A fence inside display math cannot absorb the next list", arguments: ["~~~", "```", "```swift"])
    func literalFenceInsideDisplayMath(_ marker: String) throws {
        let prefix = "$$\n" + marker
        let text = prefix + "\n$$\n- note"
        let afterMarker = NSRange(location: prefix.utf16.count, length: 0)
        let afterNote = NSRange(location: text.utf16.count, length: 0)
        #expect(MarkdownBlockEditor.returnEdit(text: text, selectedRange: afterMarker) == nil)
        let edit = try #require(MarkdownBlockEditor.returnEdit(text: text, selectedRange: afterNote))
        #expect(edit.replacementString == "\n- ")
    }

    @Test("A visual line separator cannot create a standalone math delimiter", arguments: ["\u{2028}", "\u{2029}"])
    func mathNeedsASourceLine(_ separator: String) throws {
        for prefix in ["$$" + separator + "text", "text" + separator + "$$"] {
            let text = prefix + "\n- note"
            let end = NSRange(location: text.utf16.count, length: 0)
            let edit = try #require(MarkdownBlockEditor.returnEdit(text: text, selectedRange: end))
            #expect(edit.replacementString == "\n- ")
        }
    }

    @Test("Does not continue a list marker that is literal code inside a fence")
    func doesNotContinueListMarkerInsideFencedCode() {
        // `- item` is verbatim code inside the open fence; Return must insert a
        // plain newline (nil edit), not auto-continue a list that isn't there.
        let text = "```\n- item\n```"
        let caret = NSRange(location: 10, length: 0) // end of "- item"
        #expect(MarkdownBlockEditor.returnEdit(text: text, selectedRange: caret) == nil)
    }

    @Test("Does not continue a blockquote marker that is literal code inside a fence")
    func doesNotContinueQuoteMarkerInsideFencedCode() {
        let text = "```\n> quoted\n```"
        let caret = NSRange(location: 12, length: 0) // end of "> quoted"
        #expect(MarkdownBlockEditor.returnEdit(text: text, selectedRange: caret) == nil)
    }

    @Test("Return on blank line before closing code fence exits fenced code block")
    func returnOnBlankLineBeforeClosingFenceExitsFencedCodeBlock() throws {
        let text = "```\n\n```"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return after opening code fence scaffolds editable block")
    func returnAfterOpeningFenceScaffoldsEditableBlock() throws {
        let text = "```swift"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 0))
        #expect(result.replacementString == "\n\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return after the opening fence of an already-closed block does not scaffold a second closer")
    func returnAfterClosedFenceOpenerDoesNotScaffold() {
        // Scaffolding here would split the block: the body falls out and the
        // original closer re-opens an unclosed fence over the rest of the
        // document. A plain (native) newline is the correct edit.
        let text = "```py\ncode\n```\n"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        )
        #expect(result == nil)
    }

    @Test("Return on closing code fence keeps native newline behavior")
    func returnOnClosingFenceKeepsNativeNewlineBehavior() {
        let text = "```\ncode\n```"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Return inside fenced code preserves current line indentation")
    func returnInsideFencedCodePreservesCurrentLineIndentation() throws {
        let text = "```swift\n    let value = 1\n```"
        let cursor = (text as NSString).range(of: "value").upperBound
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Return inside CRLF fenced code preserves line ending and indentation")
    func returnInsideCRLFFencedCodePreservesLineEndingAndIndentation() throws {
        let text = "```swift\r\n\tlet value = 1\r\n```"
        let cursor = (text as NSString).range(of: "value").upperBound
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\r\n\t")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 3, length: 0))
    }

    @Test("Return over selected fenced code text preserves current line indentation")
    func returnOverSelectedFencedCodeTextPreservesCurrentLineIndentation() throws {
        let text = "```swift\n    let value = 1\n```"
        let selection = (text as NSString).range(of: "value")
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        ))

        #expect(result.replacementRange == selection)
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: selection.location + 5, length: 0))
    }

    @Test("Return over selection crossing a code fence keeps native replacement")
    func returnOverSelectionCrossingCodeFenceKeepsNativeReplacement() {
        let text = "```swift\n    let value = 1\n```\nAfter"
        let ns = text as NSString
        let selection = NSRange(
            location: ns.range(of: "value").location,
            length: ns.range(of: "After").upperBound - ns.range(of: "value").location
        )
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        )

        #expect(result == nil)
    }

    @Test("Return on an indented blank code line preserves indentation when code follows")
    func returnOnIndentedBlankFencedCodeLinePreservesIndentationWhenCodeFollows() throws {
        let text = "```swift\n    \n    let value = 1\n```"
        let cursor = (text as NSString).range(of: "    \n").location + 4
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Return on blank line before closing code fence moves after existing trailing newline")
    func returnOnBlankLineBeforeClosingFenceUsesExistingTrailingNewline() throws {
        let text = "```\n\n```\nnext"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return before longer matching closing code fence exits fenced code block")
    func returnBeforeLongerMatchingClosingFenceExitsFencedCodeBlock() throws {
        let text = "```\n\n````"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Return on blank line before later closing code fence skips blank code lines")
    func returnBeforeLaterClosingFenceSkipsBlankCodeLines() throws {
        let text = "```\n\n\n```"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Return on blank line inside unclosed code fence inserts closing fence and exits")
    func returnOnBlankLineInsideUnclosedFenceInsertsClosingFenceAndExits() throws {
        let text = "```\n\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "```\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return on blank line before trailing blank lines in unclosed code fence exits")
    func returnBeforeTrailingBlankLinesInsideUnclosedFenceExits() throws {
        let text = "```\n\n\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "```\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return inside display math preserves current line indentation")
    func returnInsideDisplayMathPreservesCurrentLineIndentation() throws {
        let text = "$$\n    x &= y + z\n$$"
        let cursor = (text as NSString).range(of: "y").upperBound
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Return over selected display math text preserves current line indentation")
    func returnOverSelectedDisplayMathTextPreservesCurrentLineIndentation() throws {
        let text = "$$\n    x &= y + z\n$$"
        let selection = (text as NSString).range(of: "y")
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        ))

        #expect(result.replacementRange == selection)
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: selection.location + 5, length: 0))
    }

    @Test("Return over selection crossing display math keeps native replacement")
    func returnOverSelectionCrossingDisplayMathKeepsNativeReplacement() {
        let text = "$$\n    x &= y + z\n$$\nAfter"
        let ns = text as NSString
        let selection = NSRange(
            location: ns.range(of: "y").location,
            length: ns.range(of: "After").upperBound - ns.range(of: "y").location
        )
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        )

        #expect(result == nil)
    }

    @Test("Return on blank line before closing math block exits display math")
    func returnOnBlankLineBeforeClosingMathBlockExitsDisplayMath() throws {
        let text = "$$\nE = mc^2\n\n$$"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Return on blank line inside unclosed math block inserts closing delimiter and exits")
    func returnOnBlankLineInsideUnclosedMathBlockClosesAndExits() throws {
        let text = "$$\nE = mc^2\n\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "$$\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Return exiting math block preserves CRLF line endings")
    func returnExitingMathBlockPreservesCRLFLineEndings() throws {
        let text = "$$\r\nE = mc^2\r\n\r\n$$"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 14, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 18, length: 0))
        #expect(result.replacementString == "\r\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 20, length: 0))
    }

    @Test("Return inside math content does not continue Markdown list syntax")
    func returnInsideMathContentDoesNotContinueMarkdownListSyntax() throws {
        let text = "$$\n- literal math line\n$$"

        #expect(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ) == nil)
    }

    @Test("Command-Return finish moves after closed math block")
    func commandReturnFinishMovesAfterClosedMathBlock() throws {
        let text = "$$\nE = mc^2\n$$\nNext"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Command-Return finish adds newline after math block at EOF")
    func commandReturnFinishAddsNewlineAfterMathBlockAtEOF() throws {
        let text = "$$\nE = mc^2\n$$"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 14, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Command-Return finish adds newline after math block when caret is at EOF")
    func commandReturnFinishAddsNewlineAfterMathBlockWhenCaretIsAtEOF() throws {
        let text = "$$\nE = mc^2\n$$"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 14, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Command-Return finish moves after closed code fence")
    func commandReturnFinishMovesAfterClosedCodeFence() throws {
        let text = "```swift\nlet value = 1\n```\nNext"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 27, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Command-Return finish adds newline after code fence at EOF")
    func commandReturnFinishAddsNewlineAfterCodeFenceAtEOF() throws {
        let text = "```swift\nlet value = 1\n```"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 26, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Command-Return finish adds newline after code fence when caret is at EOF")
    func commandReturnFinishAddsNewlineAfterCodeFenceWhenCaretIsAtEOF() throws {
        let text = "```swift\nlet value = 1\n```"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 26, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Command-Return finish ignores ordinary paragraphs")
    func commandReturnFinishIgnoresOrdinaryParagraphs() {
        #expect(MarkdownBlockEditor.finishBlockEdit(
            text: "Paragraph\nNext",
            selectedRange: NSRange(location: 3, length: 0)
        ) == nil)
    }

    @Test("Command-Return finish leaves code content line endings to Return handling")
    func commandReturnFinishIgnoresCodeContentLineEnd() {
        #expect(MarkdownBlockEditor.finishBlockEdit(
            text: "```swift\nlet value = 1\n```\nNext",
            selectedRange: NSRange(location: 22, length: 0)
        ) == nil)
    }
}

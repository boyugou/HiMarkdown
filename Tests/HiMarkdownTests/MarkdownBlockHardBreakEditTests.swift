import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown block editing: hard line breaks")
struct MarkdownBlockHardBreakEditTests {
    @Test("Inserts Markdown hard line break at insertion point")
    func insertsMarkdownHardLineBreakAtInsertionPoint() throws {
        let text = "First line"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "  \n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 8, length: 0))
    }

    @Test("Hard line break preserves local CRLF line ending")
    func hardLineBreakPreservesLocalCRLFLineEnding() throws {
        let text = "First\r\nSecond line"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 14, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 14, length: 0))
        #expect(result.replacementString == "  \r\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 18, length: 0))
    }

    @Test("Hard line break replaces selected text")
    func hardLineBreakReplacesSelectedText() throws {
        let text = "First selected line"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 8)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 8))
        #expect(result.replacementString == "  \n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Hard line break on an unindented line inside an open fence inserts a plain newline")
    func hardLineBreakInsideFenceUnindentedLineInsertsPlainNewline() throws {
        // Returning nil here would fall through to NSTextView.insertLineBreak,
        // which writes U+2028 (LINE SEPARATOR) into the Markdown source.
        let text = "```\ncode\n```\n"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Hard line break on an unindented line inside an open math block inserts a plain newline")
    func hardLineBreakInsideMathBlockUnindentedLineInsertsPlainNewline() throws {
        let text = "$$\nx+y\n$$\n"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Hard line break continues unordered list item indentation")
    func hardLineBreakContinuesUnorderedListItemIndentation() throws {
        let text = "- First item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 0))
        #expect(result.replacementString == "  \n  ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 17, length: 0))
    }

    @Test("Hard line break preserves nested list indentation")
    func hardLineBreakPreservesNestedListIndentation() throws {
        let text = "  - Nested item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 15, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "  \n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 22, length: 0))
    }

    @Test("Hard line break continues ordered list item indentation")
    func hardLineBreakContinuesOrderedListItemIndentation() throws {
        let text = "1. First item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 13, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "  \n   ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 19, length: 0))
    }

    @Test("Hard line break continues task list item indentation")
    func hardLineBreakContinuesTaskListItemIndentation() throws {
        let text = "- [ ] Task"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 10, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 10, length: 0))
        #expect(result.replacementString == "  \n      ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 19, length: 0))
    }

    @Test("Hard line break continues blockquote prefix")
    func hardLineBreakContinuesBlockquotePrefix() throws {
        let text = "> Quoted text"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 13, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "  \n> ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 18, length: 0))
    }

    @Test("Hard line break preserves CRLF inside list items")
    func hardLineBreakPreservesCRLFInsideListItems() throws {
        let text = "Intro\r\n- Existing item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 22, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 22, length: 0))
        #expect(result.replacementString == "  \r\n  ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 28, length: 0))
    }

    @Test("Hard line break inside fenced code preserves indentation without Markdown spaces")
    func hardLineBreakInsideFencedCodePreservesIndentationWithoutMarkdownSpaces() throws {
        let text = "```swift\n    let value = 1\n```"
        let cursor = (text as NSString).range(of: "value").upperBound
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Hard line break inside display math preserves indentation without Markdown spaces")
    func hardLineBreakInsideDisplayMathPreservesIndentationWithoutMarkdownSpaces() throws {
        let text = "$$\n    x &= y + z\n$$"
        let cursor = (text as NSString).range(of: "y").upperBound
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Backspace at hard line break continuation start removes the hard break")
    func backspaceAtHardLineBreakContinuationStartRemovesHardBreak() throws {
        let text = "First  \nSecond"
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 3))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Backspace at list hard line break continuation removes indentation with the hard break")
    func backspaceAtListHardLineBreakContinuationRemovesIndentationWithHardBreak() throws {
        let text = "- First item  \n  second"
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 17, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 12, length: 0))
    }

    @Test("Backspace at empty list hard line break continuation removes indentation with the hard break")
    func backspaceAtEmptyListHardLineBreakContinuationRemovesIndentationWithHardBreak() throws {
        let text = "- First item  \n  "
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 17, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 12, length: 0))
    }

    @Test("Backspace at blockquote hard line break continuation removes prefix with the hard break")
    func backspaceAtBlockquoteHardLineBreakContinuationRemovesPrefixWithHardBreak() throws {
        let text = "> Quote  \n> next"
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 7, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Backspace inside hard line break continuation content falls back to native deletion")
    func backspaceInsideHardLineBreakContinuationContentFallsBackToNativeDeletion() {
        let text = "- First item  \n  second"
        let result = MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 18, length: 0)
        )

        #expect(result == nil)
    }
}

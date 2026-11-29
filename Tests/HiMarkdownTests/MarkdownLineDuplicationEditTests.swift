import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown line duplication editing")
struct MarkdownLineDuplicationEditTests {
    @Test("Duplicates current middle line below and preserves cursor column")
    func duplicatesCurrentMiddleLineBelow() throws {
        let text = "Alpha\nBeta\nGamma"
        let edit = try #require(MarkdownLineDuplicationEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 11, length: 0))
        #expect(edit.replacementString == "Beta\n")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 13, length: 0))
    }

    @Test("Duplicates final line by inserting a separating newline")
    func duplicatesFinalLineWithSeparatingNewline() throws {
        let text = "Alpha\nBeta"
        let edit = try #require(MarkdownLineDuplicationEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 10, length: 0))
        #expect(edit.replacementString == "\nBeta")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 13, length: 0))
    }

    @Test("Duplicates final CRLF line by preserving local line ending")
    func duplicatesFinalCRLFLineWithSeparatingLineEnding() throws {
        let text = "Alpha\r\nBeta"
        let edit = try #require(MarkdownLineDuplicationEdit.edit(
            text: text,
            selectedRange: NSRange(location: 9, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 11, length: 0))
        #expect(edit.replacementString == "\r\nBeta")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Duplicates every line touched by a multiline selection")
    func duplicatesTouchedLinesForMultilineSelection() throws {
        let text = "Alpha\nBeta\nGamma\nDelta"
        let selected = NSRange(location: 8, length: 8)
        let edit = try #require(MarkdownLineDuplicationEdit.edit(
            text: text,
            selectedRange: selected
        ))

        #expect(edit.replacementRange == NSRange(location: 17, length: 0))
        #expect(edit.replacementString == "Beta\nGamma\n")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 19, length: 8))
    }

    @Test("Rejects multiple selections")
    func rejectsInvalidSelectionRange() {
        let edit = MarkdownLineDuplicationEdit.edit(
            text: "Alpha",
            selectedRange: NSRange(location: 20, length: 0)
        )

        #expect(edit == nil)
    }
}

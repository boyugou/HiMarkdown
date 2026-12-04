import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown line deletion editing")
struct MarkdownLineDeletionEditTests {
    @Test("Deletes current middle line and preserves cursor column on next line")
    func deletesCurrentMiddleLine() throws {
        let text = "Alpha\nBeta\nGamma"
        let edit = try #require(MarkdownLineDeletionEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 6, length: 5))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 8, length: 0))
    }

    @Test("Deleting a long line keeps the caret on the immediately following short line")
    func clampsColumnToNextLine() throws {
        let text = "Longer line\r\n👩🏽‍💻\r\nLater"
        let ns = text as NSString
        let image = ns.range(of: "👩🏽‍💻")
        for (column, expected) in [(1, 0), (11, image.length)] {
            let edit = try #require(MarkdownLineDeletionEdit.edit(
                text: text,
                selectedRange: NSRange(location: column, length: 0)
            ))
            #expect(edit.selectedRangeAfterEdit == NSRange(location: expected, length: 0))
        }
    }

    @Test("Deletes selected line range")
    func deletesTouchedLinesForMultilineSelection() throws {
        let text = "Alpha\nBeta\nGamma\nDelta"
        let edit = try #require(MarkdownLineDeletionEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 8)
        ))

        #expect(edit.replacementRange == NSRange(location: 6, length: 11))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Deletes final line with preceding separator")
    func deletesFinalLineWithPrecedingSeparator() throws {
        let text = "Alpha\nBeta"
        let edit = try #require(MarkdownLineDeletionEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 5, length: 5))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deletes final CRLF line with the whole preceding separator")
    func deletesFinalCRLFLineWithPrecedingSeparator() throws {
        let text = "Alpha\r\nBeta"
        let edit = try #require(MarkdownLineDeletionEdit.edit(
            text: text,
            selectedRange: NSRange(location: 9, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 5, length: 6))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deleting the only line clears the document")
    func deletesOnlyLine() throws {
        let edit = try #require(MarkdownLineDeletionEdit.edit(
            text: "Alpha",
            selectedRange: NSRange(location: 2, length: 0)
        ))

        #expect(edit.replacementRange == NSRange(location: 0, length: 5))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }
}

import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown line move editing")
struct MarkdownLineMoveEditTests {
    @Test("Moves current line up and preserves cursor column")
    func movesCurrentLineUp() throws {
        let text = "Alpha\nBeta\nGamma"
        let edit = try #require(MarkdownLineMoveEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0),
            direction: .up
        ))

        #expect(edit.replacementRange == NSRange(location: 0, length: 11))
        #expect(edit.replacementString == "Beta\nAlpha\n")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Moves selected line range down and preserves selected text")
    func movesSelectedLineRangeDown() throws {
        let text = "Alpha\nBeta\nGamma\nDelta"
        let edit = try #require(MarkdownLineMoveEdit.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 8),
            direction: .down
        ))

        #expect(edit.replacementRange == NSRange(location: 6, length: 16))
        #expect(edit.replacementString == "Delta\nBeta\nGamma")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 14, length: 8))
    }

    @Test("Moving a full-line-with-newline selection down past the last line clamps the selection in bounds")
    func movingDownPastTerminatorlessLastLineClampsSelection() throws {
        // The moved block loses its trailing newline (so the document stays
        // unterminated), shrinking the document; a selection that covered that
        // newline must not run past the new end.
        let text = "Alpha\nBeta"
        let edit = try #require(MarkdownLineMoveEdit.edit(
            text: text,
            selectedRange: NSRange(location: 0, length: 6), // "Alpha\n" incl. newline
            direction: .down
        ))

        #expect(edit.replacementString == "Beta\nAlpha")
        // "Alpha" now occupies [5, 10) in the 10-char result; the selection is
        // clamped to that rather than overrunning to length 6.
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 5, length: 5))
        let newLength = (text as NSString).length - edit.replacementRange.length + (edit.replacementString as NSString)
            .length
        #expect(edit.selectedRangeAfterEdit.location + edit.selectedRangeAfterEdit.length <= newLength)
    }

    @Test("Does not move first line up")
    func doesNotMoveFirstLineUp() {
        let edit = MarkdownLineMoveEdit.edit(
            text: "Alpha\nBeta",
            selectedRange: NSRange(location: 2, length: 0),
            direction: .up
        )

        #expect(edit == nil)
    }

    @Test("Does not move last line down")
    func doesNotMoveLastLineDown() {
        let edit = MarkdownLineMoveEdit.edit(
            text: "Alpha\nBeta",
            selectedRange: NSRange(location: 8, length: 0),
            direction: .down
        )

        #expect(edit == nil)
    }

    /// Regression: moving the terminator-less last line up must not merge it
    /// with the previous line (a naive `blockText + previousLineText` produced
    /// "Alpha\nGammaBeta\n").
    @Test("Moves terminator-less last line up without merging")
    func movesLastLineUpWithoutMerging() throws {
        let edit = try #require(MarkdownLineMoveEdit.edit(
            text: "Alpha\nBeta\nGamma",
            selectedRange: NSRange(location: 11, length: 0),
            direction: .up
        ))
        let result = (NSMutableString(string: "Alpha\nBeta\nGamma"))
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result as String == "Alpha\nGamma\nBeta")
    }

    @Test("Up then down returns the document to its original form")
    func upThenDownRoundTrips() throws {
        let original = "one\ntwo\nthree\n"
        let up = try #require(MarkdownLineMoveEdit.edit(
            text: original, selectedRange: NSRange(location: 4, length: 0), direction: .up
        ))
        let afterUp = NSMutableString(string: original)
        afterUp.replaceCharacters(in: up.replacementRange, with: up.replacementString)
        #expect(afterUp as String == "two\none\nthree\n")

        let down = try #require(MarkdownLineMoveEdit.edit(
            text: afterUp as String, selectedRange: NSRange(location: 0, length: 0), direction: .down
        ))
        let afterDown = NSMutableString(string: afterUp as String)
        afterDown.replaceCharacters(in: down.replacementRange, with: down.replacementString)
        #expect(afterDown as String == original)
    }

    @Test("Preserves CRLF line endings when moving up")
    func preservesCRLFWhenMovingUp() throws {
        let edit = try #require(MarkdownLineMoveEdit.edit(
            text: "A\r\nB\r\nC\r\n", selectedRange: NSRange(location: 3, length: 0), direction: .up
        ))
        let result = NSMutableString(string: "A\r\nB\r\nC\r\n")
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result as String == "B\r\nA\r\nC\r\n")
    }
}

import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown footnote editing")
struct MarkdownFootnoteEditTests {
    @Test("Inserts a reference and appends the first definition")
    func insertsFirstFootnote() throws {
        let text = "Alpha beta"
        let edit = try #require(MarkdownFootnoteEdit.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(edit.replacements.map(\.range) == [
            NSRange(location: 5, length: 0),
            NSRange(location: 10, length: 0),
        ])
        #expect(edit.replacements.map(\.replacement) == ["[^1]", "\n\n[^1]: "])
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 22, length: 0))
    }

    @Test("Wraps selected text with a reference and appends the next numeric definition")
    func wrapsSelectionAndChoosesNextLabel() throws {
        let text = "Alpha beta\n\n[^1]: existing"
        let edit = try #require(MarkdownFootnoteEdit.edit(
            text: text,
            selectedRange: NSRange(location: 6, length: 4)
        ))

        #expect(edit.replacements.map(\.range) == [
            NSRange(location: 6, length: 4),
            NSRange(location: 26, length: 0),
        ])
        #expect(edit.replacements.map(\.replacement) == ["beta[^2]", "\n\n[^2]: "])
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 38, length: 0))
    }

    @Test("Preserves CRLF line endings when appending a definition")
    func preservesCRLF() throws {
        let text = "Alpha\r\nBeta"
        let edit = try #require(MarkdownFootnoteEdit.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(edit.replacements.map(\.replacement) == ["[^1]", "\r\n\r\n[^1]: "])
    }

    @Test("Keeps replacement ranges local for long documents")
    func keepsReplacementRangesLocalForLongDocuments() throws {
        let tail = String(repeating: "Long paragraph.\n", count: 1_000)
        let text = "Alpha beta\n" + tail
        let edit = try #require(MarkdownFootnoteEdit.edit(
            text: text,
            selectedRange: NSRange(location: 6, length: 4)
        ))

        #expect(edit.replacements.map(\.range) == [
            NSRange(location: 6, length: 4),
            NSRange(location: (text as NSString).length, length: 0),
        ])
        #expect(edit.replacements.allSatisfy { $0.range.length <= 4 })
    }
}

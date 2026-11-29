import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown underline editing")
struct MarkdownUnderlineEditTests {
    private func applied(_ text: String, _ range: NSRange) -> (string: String, selection: NSRange)? {
        guard let edit = MarkdownUnderlineEditor.edit(text: text, selectedRange: range) else { return nil }
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        return (result, edit.selectedRangeAfterEdit)
    }

    @Test("Wraps a selection in <u></u> and keeps the same text selected")
    func wrapsSelection() throws {
        let text = "make this underlined"
        let range = (text as NSString).range(of: "this")
        let out = try #require(applied(text, range))
        #expect(out.string == "make <u>this</u> underlined")
        #expect((out.string as NSString).substring(with: out.selection) == "this")
    }

    @Test("Empty selection inserts an empty pair with the caret between the tags")
    func insertsEmptyPair() throws {
        let text = "ab"
        let out = try #require(applied(text, NSRange(location: 1, length: 0)))
        #expect(out.string == "a<u></u>b")
        #expect(out.selection == NSRange(location: 1 + 3, length: 0))
    }

    @Test("Toggling off when the selection is exactly <u>word</u>")
    func togglesOffWhenSelectionSpansTags() throws {
        let text = "a <u>word</u> b"
        let range = (text as NSString).range(of: "<u>word</u>")
        let out = try #require(applied(text, range))
        #expect(out.string == "a word b")
        #expect((out.string as NSString).substring(with: out.selection) == "word")
    }

    @Test("Toggling off when the tags sit just outside the selection")
    func togglesOffWhenTagsSurroundSelection() throws {
        let text = "a <u>word</u> b"
        let range = (text as NSString).range(of: "word")
        let out = try #require(applied(text, range))
        #expect(out.string == "a word b")
        #expect((out.string as NSString).substring(with: out.selection) == "word")
    }

    @Test("Toggling off with the caret inside an underline span removes both tags")
    func togglesOffFromCaretInsideSpan() throws {
        let text = "a <u>word</u> b"
        let caret = (text as NSString).range(of: "word").location + 2
        let out = try #require(applied(text, NSRange(location: caret, length: 0)))
        #expect(out.string == "a word b")
    }

    @Test("Toggling off a partial selection inside an underline span removes the whole span")
    func togglesOffPartialSelectionInsideSpan() throws {
        let text = "<u>hello world</u>"
        let range = (text as NSString).range(of: "world")
        let out = try #require(applied(text, range))
        #expect(out.string == "hello world")
    }

    @Test("Leading and trailing whitespace stays outside the tags")
    func keepsWhitespaceOutsideTags() throws {
        let text = "x  word  y"
        let range = (text as NSString).range(of: "  word  ")
        let out = try #require(applied(text, range))
        #expect(out.string == "x  <u>word</u>  y")
    }

    @Test("Only the innermost surrounding span is removed when two are present")
    func removesCorrectSpanAmongSeveral() throws {
        let text = "<u>one</u> mid <u>two</u>"
        let range = (text as NSString).range(of: "two")
        let out = try #require(applied(text, range))
        #expect(out.string == "<u>one</u> mid two")
    }
}

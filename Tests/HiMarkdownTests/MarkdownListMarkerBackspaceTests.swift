import Foundation
import Testing
@testable import HiMarkdown

@Suite("Markdown list-marker backspace")
struct MarkdownListMarkerBackspaceTests {
    private func apply(_ text: String, caret: Int) -> (text: String, caret: Int)? {
        guard let edit = MarkdownBlockEditor.listMarkerBackspaceEdit(
            text: text,
            selectedRange: NSRange(location: caret, length: 0)
        ) else { return nil }
        let ns = NSMutableString(string: text)
        ns.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return (ns as String, edit.selectedRangeAfterEdit.location)
    }

    @Test("Top-level bullet: backspace at content start removes the marker")
    func topLevelRemovesMarker() throws {
        let result = try #require(apply("- item", caret: 2))
        #expect(result.text == "item")
        #expect(result.caret == 0)
    }

    @Test("Nested bullet: backspace at content start outdents one level")
    func nestedOutdents() throws {
        let result = try #require(apply("  - item", caret: 4))
        #expect(result.text == "- item")
        #expect(result.caret == 2)
    }

    @Test("Empty top-level bullet: backspace removes the marker")
    func emptyTopLevelRemovesMarker() throws {
        let result = try #require(apply("- ", caret: 2))
        #expect(result.text == "")
    }

    @Test("Empty nested bullet: backspace outdents to the parent level")
    func emptyNestedOutdents() throws {
        let result = try #require(apply("  - ", caret: 4))
        #expect(result.text == "- ")
    }

    @Test("Ordered list: backspace at content start removes the marker")
    func orderedRemovesMarker() throws {
        let result = try #require(apply("1. item", caret: 3))
        #expect(result.text == "item")
    }

    @Test("Task list: backspace at content start removes the whole marker")
    func taskRemovesMarker() throws {
        let result = try #require(apply("- [ ] task", caret: 6))
        #expect(result.text == "task")
    }

    @Test("Backspace mid-text is not handled (returns nil)")
    func midTextReturnsNil() {
        #expect(apply("- item", caret: 4) == nil)
    }

    @Test("Backspace on a non-list line is not handled")
    func plainLineReturnsNil() {
        #expect(apply("plain text", caret: 3) == nil)
    }
}

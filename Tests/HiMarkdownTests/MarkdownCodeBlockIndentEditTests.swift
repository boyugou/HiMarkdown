import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownCodeBlockIndentEditTests: XCTestCase {
    private func apply(_ text: String, _ range: NSRange, _ dir: MarkdownBlockIndentationDirection) -> String? {
        guard let edit = MarkdownCodeBlockIndentEdit.edit(text: text, selectedRange: range, direction: dir)
        else { return nil }
        let ns = NSMutableString(string: text)
        ns.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return ns as String
    }

    private let doc = "```\nlet x = 1\nlet y = 2\n```\n"

    func testIndentsSingleCodeLine() {
        let cursor = (doc as NSString).range(of: "let x").location
        XCTAssertEqual(
            apply(doc, NSRange(location: cursor, length: 0), .indent),
            "```\n  let x = 1\nlet y = 2\n```\n"
        )
    }

    func testOutdentsSingleCodeLine() {
        let indented = "```\n    let x = 1\n```\n"
        let cursor = (indented as NSString).range(of: "let x").location
        XCTAssertEqual(
            apply(indented, NSRange(location: cursor, length: 0), .outdent),
            "```\n  let x = 1\n```\n"
        )  // removes one 2-space unit
    }

    func testIndentsMultipleSelectedLines() {
        let start = (doc as NSString).range(of: "let x").location
        let end = NSMaxRange((doc as NSString).range(of: "let y = 2"))
        let result = apply(doc, NSRange(location: start, length: end - start), .indent)
        XCTAssertEqual(result, "```\n  let x = 1\n  let y = 2\n```\n")
    }

    func testReturnsNilOutsideCodeBlock() {
        let text = "a paragraph line\n"
        XCTAssertNil(
            apply(text, NSRange(location: 2, length: 0), .indent),
            "indent must not act on prose (Tab keeps its default there)"
        )
    }

    func testDoesNotIndentFenceLine() {
        // Caret on the opening fence is not within content range → nil.
        XCTAssertNil(apply(doc, NSRange(location: 1, length: 0), .indent))
    }

    func testOutdentNoLeadingWhitespaceIsNoOp() {
        let cursor = (doc as NSString).range(of: "let x").location
        XCTAssertNil(apply(doc, NSRange(location: cursor, length: 0), .outdent))
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class HTMLSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(HTMLSyntaxHighlighter.tokens(in: ""), [])
    }

    func testTagNameTokenizedAsKeyword() {
        let tokens = HTMLSyntaxHighlighter.tokens(in: "<div></div>")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 1, length: 3) })
    }

    func testAttributeAndValueTokenized() {
        let source = "<a href=\"x\">"
        let tokens = HTMLSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 3, length: 4) })
        XCTAssertTrue(tokens.contains { $0.kind == .string && $0.range == NSRange(location: 8, length: 3) })
    }

    func testCommentTokenized() {
        let tokens = HTMLSyntaxHighlighter.tokens(in: "<!-- hi -->")
        XCTAssertTrue(tokens.contains { $0.kind == .comment && $0.range == NSRange(location: 0, length: 11) })
    }

    func testDoctypeAsComment() {
        let tokens = HTMLSyntaxHighlighter.tokens(in: "<!DOCTYPE html>")
        XCTAssertTrue(tokens.contains { $0.kind == .comment })
    }

    func testPlainTextNotTokenized() {
        let tokens = HTMLSyntaxHighlighter.tokens(in: "just text")
        XCTAssertTrue(tokens.isEmpty)
    }
}

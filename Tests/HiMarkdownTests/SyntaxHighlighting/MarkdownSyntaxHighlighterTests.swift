import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(MarkdownSyntaxHighlighter.tokens(in: ""), [])
    }

    func testHeadingTokenizedAsKeyword() {
        let tokens = MarkdownSyntaxHighlighter.tokens(in: "# Title")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 7) })
    }

    func testInlineCodeTokenizedAsString() {
        let tokens = MarkdownSyntaxHighlighter.tokens(in: "use `cmd` now")
        XCTAssertTrue(tokens.contains { $0.kind == .string && $0.range == NSRange(location: 4, length: 5) })
    }

    func testBlockquoteMarker() {
        let tokens = MarkdownSyntaxHighlighter.tokens(in: "> quote")
        XCTAssertTrue(tokens.contains { $0.kind == .punctuation && $0.range == NSRange(location: 0, length: 1) })
    }

    func testListMarker() {
        let tokens = MarkdownSyntaxHighlighter.tokens(in: "- item")
        XCTAssertTrue(tokens.contains { $0.kind == .punctuation })
    }

    func testPlainTextEmitsNoTokens() {
        let tokens = MarkdownSyntaxHighlighter.tokens(in: "just text")
        XCTAssertTrue(tokens.isEmpty)
    }
}

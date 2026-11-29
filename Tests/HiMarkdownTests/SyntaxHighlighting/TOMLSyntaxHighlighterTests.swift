import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class TOMLSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(TOMLSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeyAssignmentIsAttribute() {
        let tokens = TOMLSyntaxHighlighter.tokens(in: "name = \"hi\"")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 0, length: 4) })
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testTableHeaderIsKeyword() {
        XCTAssertTrue(TOMLSyntaxHighlighter.tokens(in: "[package]\nname = \"x\"").contains { $0.kind == .keyword })
        XCTAssertTrue(TOMLSyntaxHighlighter.tokens(in: "[[bin]]\nname = \"x\"").contains { $0.kind == .keyword })
    }

    func testCommentAndNumberAndBool() {
        XCTAssertTrue(TOMLSyntaxHighlighter.tokens(in: "# a comment").contains { $0.kind == .comment })
        XCTAssertTrue(TOMLSyntaxHighlighter.tokens(in: "port = 8080").contains { $0.kind == .number })
        XCTAssertTrue(TOMLSyntaxHighlighter.tokens(in: "enabled = true").contains { $0.kind == .keyword })
    }

    func testDottedKey() {
        let tokens = TOMLSyntaxHighlighter.tokens(in: "a.b.c = 1")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 0, length: 5) })
    }

    func testDispatcherResolvesToml() {
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "k = 1", language: "toml"))
    }
}

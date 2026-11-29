import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class BashSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(BashSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordRecognized() {
        let tokens = BashSyntaxHighlighter.tokens(in: "if true; then echo hi; fi")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 2) })
    }

    func testHashComment() {
        let tokens = BashSyntaxHighlighter.tokens(in: "echo a # comment")
        XCTAssertTrue(tokens.contains { $0.kind == .comment })
    }

    func testDoubleQuotedString() {
        let tokens = BashSyntaxHighlighter.tokens(in: "echo \"hi\"")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testSingleQuotedString() {
        let tokens = BashSyntaxHighlighter.tokens(in: "echo 'hi'")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testVariableReference() {
        let tokens = BashSyntaxHighlighter.tokens(in: "echo $HOME")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 5, length: 5) })
    }

    func testNumberTokenized() {
        let tokens = BashSyntaxHighlighter.tokens(in: "x=42")
        XCTAssertTrue(tokens.contains { $0.kind == .number })
    }

    func testUnknownIdentifierNotTokenized() {
        let tokens = BashSyntaxHighlighter.tokens(in: "foobar")
        XCTAssertTrue(tokens.isEmpty)
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SwiftSyntaxHighlighterTests: XCTestCase {
    func testEmptySourceReturnsNoTokens() {
        XCTAssertEqual(SwiftSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordRecognized() {
        let tokens = SwiftSyntaxHighlighter.tokens(in: "func greet() {}")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 4) })
    }

    func testLineCommentTokenized() {
        let source = "let x = 1 // trailing"
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        let comment = tokens.first { $0.kind == .comment }
        XCTAssertEqual(comment?.range, NSRange(location: 10, length: 11))
    }

    func testBlockCommentTokenized() {
        let source = "/* block */ let x = 1"
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .comment && $0.range == NSRange(location: 0, length: 11) })
    }

    func testDoubleQuotedStringTokenized() {
        let source = "let s = \"hi\""
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .string && $0.range == NSRange(location: 8, length: 4) })
    }

    func testNumberTokenized() {
        let source = "let n = 42"
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .number && $0.range == NSRange(location: 8, length: 2) })
    }

    func testCapitalizedIdentifierTreatedAsType() {
        let source = "let x: String = \"\""
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .type && $0.range == NSRange(location: 7, length: 6) })
    }

    func testUnknownIdentifierEmitsNoToken() {
        let source = "foo"
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.isEmpty)
    }

    func testAttributeTokenized() {
        let source = "@objc class A {}"
        let tokens = SwiftSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 0, length: 5) })
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class JavaScriptSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(JavaScriptSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordRecognized() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "const x = 1")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 5) })
    }

    func testLineComment() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "x // tail")
        XCTAssertTrue(tokens.contains { $0.kind == .comment && $0.range == NSRange(location: 2, length: 7) })
    }

    func testBlockComment() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "/* a */ x")
        XCTAssertTrue(tokens.contains { $0.kind == .comment && $0.range == NSRange(location: 0, length: 7) })
    }

    func testStringTokenized() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "x = \"hi\"")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testTemplateLiteralTokenized() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "x = `hi`")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testNumberTokenized() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "x = 3.14")
        XCTAssertTrue(tokens.contains { $0.kind == .number })
    }

    func testTypeIdentifier() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "Foo")
        XCTAssertTrue(tokens.contains { $0.kind == .type })
    }

    func testUnknownIdentifierNotTokenized() {
        let tokens = JavaScriptSyntaxHighlighter.tokens(in: "foo")
        XCTAssertTrue(tokens.isEmpty)
    }
}

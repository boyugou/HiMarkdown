import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class PythonSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(PythonSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordRecognized() {
        let tokens = PythonSyntaxHighlighter.tokens(in: "def f(): pass")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 3) })
    }

    func testHashComment() {
        let source = "x = 1 # tail"
        let tokens = PythonSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .comment && $0.range == NSRange(location: 6, length: 6) })
    }

    func testTripleQuotedString() {
        let source = "\"\"\"doc\"\"\""
        let tokens = PythonSyntaxHighlighter.tokens(in: source)
        XCTAssertTrue(tokens.contains { $0.kind == .string && $0.range == NSRange(location: 0, length: 9) })
    }

    func testSingleQuotedString() {
        let tokens = PythonSyntaxHighlighter.tokens(in: "x = 'hi'")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testNumberTokenized() {
        let tokens = PythonSyntaxHighlighter.tokens(in: "x = 0x1F")
        XCTAssertTrue(tokens.contains { $0.kind == .number })
    }

    func testBuiltinTypeRecognized() {
        let tokens = PythonSyntaxHighlighter.tokens(in: "int")
        XCTAssertTrue(tokens.contains { $0.kind == .type })
    }

    func testUnknownIdentifierNotTokenized() {
        let tokens = PythonSyntaxHighlighter.tokens(in: "foo")
        XCTAssertTrue(tokens.isEmpty)
    }

    func testDecorator() {
        let tokens = PythonSyntaxHighlighter.tokens(in: "@staticmethod")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute })
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class JSONSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(JSONSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordRecognized() {
        let tokens = JSONSyntaxHighlighter.tokens(in: "true")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 4) })
    }

    func testStringValueTokenized() {
        let tokens = JSONSyntaxHighlighter.tokens(in: "\"value\"")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testKeyTokenizedAsAttribute() {
        let tokens = JSONSyntaxHighlighter.tokens(in: "{\"name\": \"x\"}")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 1, length: 6) })
        XCTAssertTrue(tokens.contains { $0.kind == .string && $0.range == NSRange(location: 9, length: 3) })
    }

    func testNumberTokenized() {
        let tokens = JSONSyntaxHighlighter.tokens(in: "-12.5")
        XCTAssertTrue(tokens.contains { $0.kind == .number })
    }

    func testNullKeyword() {
        let tokens = JSONSyntaxHighlighter.tokens(in: "null")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword })
    }

    func testUnknownIdentifierNotTokenized() {
        let tokens = JSONSyntaxHighlighter.tokens(in: "abc")
        XCTAssertTrue(tokens.isEmpty)
    }
}

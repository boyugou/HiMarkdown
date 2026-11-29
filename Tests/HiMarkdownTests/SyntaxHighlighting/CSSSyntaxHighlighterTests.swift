import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class CSSSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(CSSSyntaxHighlighter.tokens(in: ""), [])
    }

    func testAtRuleTokenizedAsKeyword() {
        let tokens = CSSSyntaxHighlighter.tokens(in: "@media screen {}")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 6) })
    }

    func testPropertyNameTokenizedAsAttribute() {
        let tokens = CSSSyntaxHighlighter.tokens(in: "color: red;")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 0, length: 5) })
    }

    func testBlockComment() {
        let tokens = CSSSyntaxHighlighter.tokens(in: "/* x */")
        XCTAssertTrue(tokens.contains { $0.kind == .comment })
    }

    func testStringTokenized() {
        let tokens = CSSSyntaxHighlighter.tokens(in: "content: \"hi\";")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
    }

    func testNumberWithUnit() {
        let tokens = CSSSyntaxHighlighter.tokens(in: "width: 12px;")
        XCTAssertTrue(tokens.contains { $0.kind == .number })
    }

    func testNonPropertyIdentifierNotTokenized() {
        let tokens = CSSSyntaxHighlighter.tokens(in: "red")
        XCTAssertTrue(tokens.isEmpty)
    }
}

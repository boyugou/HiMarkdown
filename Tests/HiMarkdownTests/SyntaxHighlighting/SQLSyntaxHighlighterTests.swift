import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SQLSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(SQLSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordsAreCaseInsensitive() {
        let upper = SQLSyntaxHighlighter.tokens(in: "SELECT * FROM t")
        let lower = SQLSyntaxHighlighter.tokens(in: "select * from t")
        XCTAssertTrue(upper.contains { $0.kind == .keyword })
        XCTAssertTrue(lower.contains { $0.kind == .keyword })
        XCTAssertEqual(
            upper.filter { $0.kind == .keyword }.count,
            lower.filter { $0.kind == .keyword }.count
        )
    }

    func testDashAndBlockComments() {
        XCTAssertTrue(SQLSyntaxHighlighter.tokens(in: "-- note").contains { $0.kind == .comment })
        XCTAssertTrue(SQLSyntaxHighlighter.tokens(in: "/* note */").contains { $0.kind == .comment })
    }

    func testSingleQuotedStringAndNumber() {
        let tokens = SQLSyntaxHighlighter.tokens(in: "WHERE name = 'Bob' AND age = 30")
        XCTAssertTrue(tokens.contains { $0.kind == .string })
        XCTAssertTrue(tokens.contains { $0.kind == .number })
    }

    func testDispatcherResolvesSQLDialects() {
        for lang in ["sql", "mysql", "postgresql", "sqlite"] {
            XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "SELECT 1", language: lang), lang)
        }
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class PHPSyntaxHighlighterTests: XCTestCase {
    private func token(_ source: String, _ text: String) -> SyntaxToken.Kind? {
        let ns = source as NSString
        return PHPSyntaxHighlighter.tokens(in: source)
            .first { ns.substring(with: $0.range) == text }?.kind
    }

    func testKeywordsVariablesAndComments() {
        let src = "function greet($name) {\n    return $name; // out\n}"
        XCTAssertEqual(token(src, "function"), .keyword)
        XCTAssertEqual(token(src, "return"), .keyword)
        XCTAssertEqual(token(src, "$name"), .attribute)
        XCTAssertEqual(token(src, "// out"), .comment)
    }

    func testHashCommentAndStrings() {
        let src = "$x = \"hi\"; # note\n$y = 'world';"
        XCTAssertEqual(token(src, "\"hi\""), .string)
        XCTAssertEqual(token(src, "'world'"), .string)
        XCTAssertEqual(token(src, "# note"), .comment)
    }

    func testCaseInsensitiveKeywordsAndTypes() {
        let src = "class Order extends Base { CONST X = 1; }"
        XCTAssertEqual(token(src, "class"), .keyword)
        XCTAssertEqual(token(src, "CONST"), .keyword)   // PHP keywords are case-insensitive
        XCTAssertEqual(token(src, "Order"), .type)
        XCTAssertEqual(token(src, "Base"), .type)
    }

    func testBlockCommentAndNumber() {
        let src = "/* doc */ $n = 42;"
        XCTAssertEqual(token(src, "/* doc */"), .comment)
        XCTAssertEqual(token(src, "42"), .number)
    }

    func testResolvesViaAliases() {
        for alias in ["php", "php5", "phtml"] {
            XCTAssertNotNil(
                SyntaxHighlightDispatcher.tokens(in: "$x = 1;", language: alias),
                "\(alias) should resolve to the PHP highlighter"
            )
        }
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RubySyntaxHighlighterTests: XCTestCase {
    /// Kind of the first token whose source text equals `text`, or nil.
    private func token(_ source: String, _ text: String) -> SyntaxToken.Kind? {
        let ns = source as NSString
        return RubySyntaxHighlighter.tokens(in: source)
            .first { ns.substring(with: $0.range) == text }?.kind
    }

    private func hasTokenPrefixed(_ source: String, _ prefix: String) -> Bool {
        let ns = source as NSString
        return RubySyntaxHighlighter.tokens(in: source)
            .contains { ns.substring(with: $0.range).hasPrefix(prefix) }
    }

    func testKeywordsConstantsAndMethods() {
        let src = "class Foo\n  def bar?\n    return nil\n  end\nend"
        XCTAssertEqual(token(src, "class"), .keyword)
        XCTAssertEqual(token(src, "def"), .keyword)
        XCTAssertEqual(token(src, "return"), .keyword)
        XCTAssertEqual(token(src, "nil"), .keyword)
        XCTAssertEqual(token(src, "Foo"), .type)   // capitalized constant
    }

    func testCommentsAndStrings() {
        let src = "x = \"hi\" # trailing\ny = 'world'"
        XCTAssertEqual(token(src, "\"hi\""), .string)
        XCTAssertEqual(token(src, "'world'"), .string)
        XCTAssertEqual(token(src, "# trailing"), .comment)
    }

    func testSymbolsAndVariables() {
        let src = "@name = :active\n@@count = 0\n$global = 1"
        XCTAssertEqual(token(src, "@name"), .attribute)
        XCTAssertEqual(token(src, ":active"), .attribute)
        XCTAssertEqual(token(src, "@@count"), .attribute)
        XCTAssertEqual(token(src, "$global"), .attribute)
    }

    func testScopeOperatorDoesNotBecomeSymbol() {
        // `::Foo` — the constant must be a type, not a `:Foo` symbol.
        let src = "x = ::Foo"
        XCTAssertEqual(token(src, "Foo"), .type)
        XCTAssertFalse(hasTokenPrefixed(src, ":"), "the :: scope operator must not produce a symbol token")
    }

    func testBlockComment() {
        let src = "=begin\ndocs here\n=end\nx = 1"
        XCTAssertEqual(token(src, "=begin\ndocs here\n=end"), .comment)
    }

    func testNumber() {
        XCTAssertEqual(token("count = 42", "42"), .number)
    }

    func testResolvesViaAliases() {
        for alias in ["ruby", "rb", "gemfile", "rake"] {
            XCTAssertNotNil(
                SyntaxHighlightDispatcher.tokens(in: "def f; end", language: alias),
                "\(alias) should resolve to the Ruby highlighter"
            )
        }
    }
}

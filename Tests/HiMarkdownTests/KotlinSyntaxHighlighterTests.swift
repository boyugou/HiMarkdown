import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class KotlinSyntaxHighlighterTests: XCTestCase {
    private func token(_ source: String, _ text: String) -> SyntaxToken.Kind? {
        let ns = source as NSString
        return KotlinSyntaxHighlighter.tokens(in: source)
            .first { ns.substring(with: $0.range) == text }?.kind
    }

    func testKeywordsTypesAndComments() {
        let src = "fun main() {\n    val n: Int = 42 // count\n}"
        XCTAssertEqual(token(src, "fun"), .keyword)
        XCTAssertEqual(token(src, "val"), .keyword)
        XCTAssertEqual(token(src, "Int"), .type)       // capitalized type
        XCTAssertEqual(token(src, "42"), .number)
        XCTAssertEqual(token(src, "// count"), .comment)
    }

    func testStrings() {
        let src = "val s = \"hello\"\nval raw = \"\"\"multi\nline\"\"\""
        XCTAssertEqual(token(src, "\"hello\""), .string)
        XCTAssertEqual(token(src, "\"\"\"multi\nline\"\"\""), .string)
    }

    func testBlockCommentAndAnnotation() {
        let src = "@Override\n/* block */\nclass Foo"
        XCTAssertEqual(token(src, "@Override"), .attribute)
        XCTAssertEqual(token(src, "/* block */"), .comment)
        XCTAssertEqual(token(src, "class"), .keyword)
        XCTAssertEqual(token(src, "Foo"), .type)
    }

    func testResolvesViaAliases() {
        for alias in ["kotlin", "kt", "kts"] {
            XCTAssertNotNil(
                SyntaxHighlightDispatcher.tokens(in: "fun f() {}", language: alias),
                "\(alias) should resolve to the Kotlin highlighter"
            )
        }
    }
}

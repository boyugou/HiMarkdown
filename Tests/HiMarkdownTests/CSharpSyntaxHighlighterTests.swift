import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class CSharpSyntaxHighlighterTests: XCTestCase {
    private func token(_ source: String, _ text: String) -> SyntaxToken.Kind? {
        let ns = source as NSString
        return CSharpSyntaxHighlighter.tokens(in: source)
            .first { ns.substring(with: $0.range) == text }?.kind
    }

    func testKeywordsTypesAndComments() {
        let src = "public class Widget {\n    int n = 7; // field\n}"
        XCTAssertEqual(token(src, "public"), .keyword)
        XCTAssertEqual(token(src, "class"), .keyword)
        XCTAssertEqual(token(src, "int"), .keyword)   // built-in alias
        XCTAssertEqual(token(src, "Widget"), .type)   // PascalCase
        XCTAssertEqual(token(src, "7"), .number)
        XCTAssertEqual(token(src, "// field"), .comment)
    }

    func testStringsRegularVerbatimInterpolated() {
        let src = "var a = \"plain\";\nvar b = @\"C:\\path\";\nvar c = $\"hi {name}\";"
        XCTAssertEqual(token(src, "\"plain\""), .string)
        XCTAssertEqual(token(src, "@\"C:\\path\""), .string)
        XCTAssertEqual(token(src, "$\"hi {name}\""), .string)
    }

    func testBlockComment() {
        let src = "/* doc */ void F() {}"
        XCTAssertEqual(token(src, "/* doc */"), .comment)
        XCTAssertEqual(token(src, "void"), .keyword)
    }

    func testResolvesViaAliases() {
        for alias in ["csharp", "cs", "c#", "dotnet"] {
            XCTAssertNotNil(
                SyntaxHighlightDispatcher.tokens(in: "void F(){}", language: alias),
                "\(alias) should resolve to the C# highlighter"
            )
        }
    }

    func testCSharpAliasIsNotCFamily() {
        // "c#" must resolve to C#, not the C/C++ ("c") highlighter.
        let src = "var x = $\"v\";"
        XCTAssertEqual(
            SyntaxHighlightDispatcher.tokens(in: src, language: "c#"),
            CSharpSyntaxHighlighter.tokens(in: src)
        )
    }
}

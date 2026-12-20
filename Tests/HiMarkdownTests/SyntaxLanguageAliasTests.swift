import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Fence-language aliases must resolve to the same highlighter (and therefore
/// the same tokens) as their canonical language; an unknown identifier must
/// stay unhighlighted.
final class SyntaxLanguageAliasTests: XCTestCase {
    private func tokens(_ source: String, _ language: String) -> [SyntaxToken]? {
        SyntaxHighlightDispatcher.tokens(in: source, language: language)
    }

    private func assertAlias(
        _ alias: String,
        matches canonical: String,
        on source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let aliasTokens = tokens(source, alias)
        let canonicalTokens = tokens(source, canonical)
        XCTAssertNotNil(aliasTokens, "alias \(alias) should resolve to a highlighter", file: file, line: line)
        XCTAssertEqual(
            aliasTokens,
            canonicalTokens,
            "alias \(alias) should tokenize like \(canonical)",
            file: file,
            line: line
        )
    }

    func testCommonAliasesResolveToCanonicalHighlighter() {
        assertAlias("node", matches: "javascript", on: "const x = 1 // hi")
        assertAlias("mjs", matches: "javascript", on: "export const y = 2")
        assertAlias("json5", matches: "json", on: "{ \"a\": 1, \"b\": true }")
        assertAlias("jsonc", matches: "json", on: "{ \"a\": null }")
        assertAlias("console", matches: "bash", on: "echo $HOME # comment")
        assertAlias("ksh", matches: "bash", on: "for i in 1 2 3; do echo $i; done")
        assertAlias("htm", matches: "html", on: "<div class=\"x\">hi</div>")
        assertAlias("python3", matches: "python", on: "def f(x):\n    return x  # c")
        assertAlias("h++", matches: "cpp", on: "int main() { return 0; }")
        assertAlias("mkd", matches: "markdown", on: "# Title\n- item")
    }

    func testAliasIsCaseInsensitive() {
        assertAlias("JSON5", matches: "json", on: "{ \"a\": 1 }")
        assertAlias("Node", matches: "javascript", on: "let z = 3")
    }

    func testUnknownLanguageStaysUnhighlighted() {
        XCTAssertNil(tokens("some code", "definitely-not-a-language"))
        XCTAssertNil(SyntaxHighlightDispatcher.tokens(in: "some code", language: nil))
    }
}

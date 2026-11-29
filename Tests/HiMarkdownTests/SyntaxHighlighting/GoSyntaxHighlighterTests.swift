import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class GoSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(GoSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordTokenized() {
        let tokens = GoSyntaxHighlighter.tokens(in: "func main() {}")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword && $0.range == NSRange(location: 0, length: 4) })
    }

    func testLineAndBlockComments() {
        XCTAssertTrue(GoSyntaxHighlighter.tokens(in: "// note").contains { $0.kind == .comment })
        XCTAssertTrue(GoSyntaxHighlighter.tokens(in: "/* note */").contains { $0.kind == .comment })
    }

    func testInterpretedAndRawStrings() {
        XCTAssertTrue(GoSyntaxHighlighter.tokens(in: "\"hi\"").contains { $0.kind == .string })
        XCTAssertTrue(GoSyntaxHighlighter.tokens(in: "`raw\nstring`").contains { $0.kind == .string })
    }

    func testRuneLiteralAndNumber() {
        XCTAssertTrue(GoSyntaxHighlighter.tokens(in: "'x'").contains { $0.kind == .string })
        XCTAssertTrue(GoSyntaxHighlighter.tokens(in: "x := 42").contains { $0.kind == .number })
    }

    func testCapitalizedIdentifierIsType() {
        let tokens = GoSyntaxHighlighter.tokens(in: "var w Writer")
        XCTAssertTrue(tokens.contains { $0.kind == .type })
        XCTAssertTrue(tokens.contains { $0.kind == .keyword })  // var
    }

    func testDispatcherResolvesGoAndGolang() {
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "func f() {}", language: "go"))
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "func f() {}", language: "golang"))
    }
}

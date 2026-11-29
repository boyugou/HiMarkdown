import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SyntaxHighlightDispatcherTests: XCTestCase {
    func testReturnsKeywordTokenForSwiftSource() {
        let tokens = SyntaxHighlightDispatcher.tokens(in: "let x = 1", language: "swift")
        XCTAssertNotNil(tokens)
        let keyword = tokens?.first { $0.kind == .keyword }
        XCTAssertEqual(keyword?.range, NSRange(location: 0, length: 3))
    }

    func testReturnsNilForNilLanguage() {
        XCTAssertNil(SyntaxHighlightDispatcher.tokens(in: "let x = 1", language: nil))
    }

    func testReturnsNilForUnknownLanguage() {
        XCTAssertNil(SyntaxHighlightDispatcher.tokens(in: "let x = 1", language: "esoteric-lang"))
    }

    func testReturnsNilForEmptyLanguage() {
        XCTAssertNil(SyntaxHighlightDispatcher.tokens(in: "let x = 1", language: ""))
    }

    func testTypeScriptAliasReusesJavaScriptHighlighter() {
        let tokens = SyntaxHighlightDispatcher.tokens(in: "const a = 1", language: "ts")
        XCTAssertNotNil(tokens)
        XCTAssertTrue(tokens!.contains { $0.kind == .keyword })
    }

    func testPythonShortAliasResolves() {
        let tokens = SyntaxHighlightDispatcher.tokens(in: "def f(): pass", language: "py")
        XCTAssertNotNil(tokens)
        XCTAssertTrue(tokens!.contains { $0.kind == .keyword })
    }

    func testLanguageHintAfterIdentifierIsIgnored() {
        let tokens = SyntaxHighlightDispatcher.tokens(in: "let x = 1", language: "swift wrap=true")
        XCTAssertNotNil(tokens)
    }

    func testCaseInsensitiveLanguageMatch() {
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "{}", language: "JSON"))
    }
}

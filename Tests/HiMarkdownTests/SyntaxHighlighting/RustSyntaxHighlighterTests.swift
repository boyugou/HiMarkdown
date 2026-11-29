import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RustSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(RustSyntaxHighlighter.tokens(in: ""), [])
    }

    func testKeywordsTypesAndComments() {
        let tokens = RustSyntaxHighlighter.tokens(in: "fn main() { let x: String = String::new(); } // c")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword })  // fn / let
        XCTAssertTrue(tokens.contains { $0.kind == .type })     // String
        XCTAssertTrue(tokens.contains { $0.kind == .comment })
    }

    func testCharLiteralIsString() {
        XCTAssertTrue(RustSyntaxHighlighter.tokens(in: "let c = 'x';").contains { $0.kind == .string })
        XCTAssertTrue(RustSyntaxHighlighter.tokens(in: "let n = '\\n';").contains { $0.kind == .string })
    }

    func testLifetimeNotTreatedAsString() {
        // `'a` is a lifetime; it must not start an unterminated string that
        // swallows the rest of the line.
        let tokens = RustSyntaxHighlighter.tokens(in: "fn f<'a>(x: &'a str) -> &'a str { x }")
        XCTAssertTrue(tokens.contains { $0.kind == .keyword })  // fn / str? (str is lowercase, not type)
        XCTAssertFalse(tokens.contains { $0.kind == .string })  // no string literals here
    }

    func testNumberAndBlockComment() {
        XCTAssertTrue(RustSyntaxHighlighter.tokens(in: "let n = 42;").contains { $0.kind == .number })
        XCTAssertTrue(RustSyntaxHighlighter.tokens(in: "/* block */ let x = 1;").contains { $0.kind == .comment })
    }

    func testRawStringIncludesDelimiters() {
        let tokens = RustSyntaxHighlighter.tokens(in: "let s = r\"raw\";")
        let strings = tokens.filter { $0.kind == .string }
        XCTAssertEqual(strings.count, 1)
        XCTAssertEqual(strings[0].range, NSRange(location: 8, length: 6))  // r"raw"
    }

    func testRawStringEmbeddedQuoteDoesNotTerminate() {
        // The literal ends only at `"#`, so the inner `"` is part of the string
        // and the rest of the line is not mis-tokenized.
        let src = "let s = r#\"a \" b\"#;"
        let strings = RustSyntaxHighlighter.tokens(in: src).filter { $0.kind == .string }
        XCTAssertEqual(strings.count, 1)
        XCTAssertEqual((src as NSString).substring(with: strings[0].range), "r#\"a \" b\"#")
    }

    func testByteRawStringRecognized() {
        let src = "let s = br#\"bytes\"#;"
        let strings = RustSyntaxHighlighter.tokens(in: src).filter { $0.kind == .string }
        XCTAssertEqual(strings.count, 1)
        XCTAssertEqual((src as NSString).substring(with: strings[0].range), "br#\"bytes\"#")
    }

    func testIdentifierStartingWithRIsNotRawString() {
        // `read` / `result` begin with `r` but are not raw strings.
        let tokens = RustSyntaxHighlighter.tokens(in: "let result = read();")
        XCTAssertFalse(tokens.contains { $0.kind == .string })
    }

    func testDispatcherResolvesRust() {
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "fn f() {}", language: "rust"))
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "fn f() {}", language: "rs"))
    }
}

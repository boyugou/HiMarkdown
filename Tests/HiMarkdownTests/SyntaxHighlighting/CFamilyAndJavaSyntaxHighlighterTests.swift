import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class CFamilyAndJavaSyntaxHighlighterTests: XCTestCase {
    func testCKeywordsAndPreprocessor() {
        let tokens = CFamilySyntaxHighlighter.tokens(in: "#include <stdio.h>\nint main() { return 0; }")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute })  // #include
        XCTAssertTrue(tokens.contains { $0.kind == .keyword })    // int / return
        XCTAssertTrue(tokens.contains { $0.kind == .number })     // 0
    }

    func testCStringAndCharAndComments() {
        XCTAssertTrue(CFamilySyntaxHighlighter.tokens(in: "\"hi\"").contains { $0.kind == .string })
        XCTAssertTrue(CFamilySyntaxHighlighter.tokens(in: "'a'").contains { $0.kind == .string })
        XCTAssertTrue(CFamilySyntaxHighlighter.tokens(in: "// c").contains { $0.kind == .comment })
        XCTAssertTrue(CFamilySyntaxHighlighter.tokens(in: "/* c */").contains { $0.kind == .comment })
    }

    func testCppKeywordsResolveViaDispatcher() {
        for lang in ["c", "cpp", "c++"] {
            XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "class Foo {};", language: lang), lang)
        }
    }

    func testJavaKeywordsAnnotationsTypes() {
        let tokens = JavaSyntaxHighlighter.tokens(in: "@Override public void run() { String s; }")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute })  // @Override
        XCTAssertTrue(tokens.contains { $0.kind == .keyword })    // public/void
        XCTAssertTrue(tokens.contains { $0.kind == .type })       // String
    }

    func testJavaResolvesViaDispatcher() {
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "class A {}", language: "java"))
    }

    func testEmptySources() {
        XCTAssertEqual(CFamilySyntaxHighlighter.tokens(in: ""), [])
        XCTAssertEqual(JavaSyntaxHighlighter.tokens(in: ""), [])
    }
}

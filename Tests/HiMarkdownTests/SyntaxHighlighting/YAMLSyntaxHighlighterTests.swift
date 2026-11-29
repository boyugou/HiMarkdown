import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class YAMLSyntaxHighlighterTests: XCTestCase {
    func testEmptySource() {
        XCTAssertEqual(YAMLSyntaxHighlighter.tokens(in: ""), [])
    }

    func testMappingKeyIsAttribute() {
        let tokens = YAMLSyntaxHighlighter.tokens(in: "name: Hi Markdown")
        XCTAssertTrue(tokens.contains { $0.kind == .attribute && $0.range == NSRange(location: 0, length: 4) })
    }

    func testNestedAndListKeys() {
        let tokens = YAMLSyntaxHighlighter.tokens(in: "items:\n  - id: 1\n    name: x")
        // Keys at indented and list-item positions are attributes.
        XCTAssertTrue(tokens.contains { $0.kind == .attribute })
        XCTAssertTrue(tokens.contains { $0.kind == .number })  // the 1
    }

    func testComment() {
        XCTAssertTrue(YAMLSyntaxHighlighter.tokens(in: "# a comment").contains { $0.kind == .comment })
        XCTAssertTrue(YAMLSyntaxHighlighter.tokens(in: "key: value # trailing").contains { $0.kind == .comment })
    }

    func testStringsAndScalars() {
        XCTAssertTrue(YAMLSyntaxHighlighter.tokens(in: "key: \"quoted\"").contains { $0.kind == .string })
        XCTAssertTrue(YAMLSyntaxHighlighter.tokens(in: "enabled: true").contains { $0.kind == .keyword })
        XCTAssertTrue(YAMLSyntaxHighlighter.tokens(in: "value: null").contains { $0.kind == .keyword })
    }

    func testDocMarker() {
        XCTAssertTrue(YAMLSyntaxHighlighter.tokens(in: "---\nkey: v").contains { $0.kind == .keyword })
    }

    func testDispatcherResolvesYamlAndYml() {
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "k: v", language: "yaml"))
        XCTAssertNotNil(SyntaxHighlightDispatcher.tokens(in: "k: v", language: "yml"))
    }
}

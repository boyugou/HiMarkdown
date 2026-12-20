import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownEmojiSpanParsingTests: XCTestCase {
    private func spans(in source: String) -> [MarkdownSpan] {
        MarkdownParser().parse(source).spans
    }

    private func emojiSpans(in source: String) -> [MarkdownSpan] {
        spans(in: source).filter { span in
            if case .emoji = span.kind { return true }
            return false
        }
    }

    func testParsesSmileShortcode() {
        let source = ":smile:"
        let found = emojiSpans(in: source)
        XCTAssertEqual(found.count, 1)
        guard case let .emoji(name) = found[0].kind else {
            return XCTFail("Expected emoji kind")
        }
        XCTAssertEqual(name, "smile")
        XCTAssertEqual(found[0].sourceRange, NSRange(location: 0, length: 7))
        XCTAssertEqual(found[0].openingMarkupRange, NSRange(location: 0, length: 1))
        XCTAssertEqual(found[0].contentRange, NSRange(location: 1, length: 5))
        XCTAssertEqual(found[0].closingMarkupRange, NSRange(location: 6, length: 1))
    }

    func testUnknownShortcodeProducesNoSpan() {
        XCTAssertTrue(emojiSpans(in: ":notashortcode:").isEmpty)
    }

    func testEscapedShortcodeProducesNoSpan() {
        XCTAssertTrue(emojiSpans(in: "\\:smile:").isEmpty)
    }

    func testShortcodeInFencedCodeBlockIsExcluded() {
        let source = "```\n:smile:\n```"
        XCTAssertTrue(emojiSpans(in: source).isEmpty)
    }

    func testInlineCodeRetainsShortcodesAndFootnoteSyntax() {
        let source = "**Run `echo :smile: [^demo] ==sample==`** then :fire:"
        let syntax = spans(in: source)
        let inner = (source as NSString).range(of: "echo :smile: [^demo] ==sample==")
        for span in syntax
            where span.sourceRange.location >= inner.location && NSMaxRange(span.sourceRange) <= NSMaxRange(inner) {
            XCTFail("Markup inside a code sample should remain literal: \(span.kind)")
        }
        XCTAssertEqual(emojiSpans(in: source).map(\.sourceRange), [(source as NSString).range(of: ":fire:")])
        XCTAssertTrue(syntax.contains { $0.kind == .strong })
        XCTAssertTrue(syntax.contains { $0.kind == .code })
    }

    func testShortcodeAtOffsetWithinText() {
        let source = "a :fire: b"
        let found = emojiSpans(in: source)
        XCTAssertEqual(found.count, 1)
        guard case let .emoji(name) = found[0].kind else {
            return XCTFail("Expected emoji kind")
        }
        XCTAssertEqual(name, "fire")
        XCTAssertEqual(found[0].sourceRange, NSRange(location: 2, length: 6))
    }
}

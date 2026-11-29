import XCTest
@testable import MarkdownCore

/// Exercises `MarkdownCore`'s public surface in isolation (no app module), so the
/// extracted engine is proven to compile and parse standalone — the property the
/// iOS/iPadOS app and any other consumer will depend on.
final class MarkdownCoreSmokeTests: XCTestCase {
    func testParsesHeadingAndEmphasisStandalone() {
        let parser = MarkdownParser()
        let parsed = parser.parse("# Title\n\nSome **bold** and *italic* text.")

        XCTAssertEqual(parsed.source, "# Title\n\nSome **bold** and *italic* text.")
        XCTAssertTrue(parsed.blocks.contains { if case .heading = $0.kind { return true }; return false })
        XCTAssertTrue(parsed.spans.contains { $0.kind == .strong })
        XCTAssertTrue(parsed.spans.contains { $0.kind == .emphasis })
    }

    func testParsesTaskListItem() {
        let parsed = MarkdownParser().parse("- [x] done\n- [ ] todo")
        let completed = parsed.blocks.compactMap { block -> Bool? in
            if case let .taskListItem(isCompleted) = block.kind { return isCompleted }
            return nil
        }
        XCTAssertEqual(completed, [true, false])
    }

    func testInlineSpanParsingStandalone() {
        let spans = MarkdownParser().parseInlineSpans("a `code` span")
        XCTAssertTrue(spans.contains { $0.kind == .code })
    }

    func testLiteralSourceEqualityAcrossNativeAndFoundationStrings() {
        // Reordered combining marks can be canonically equivalent even with
        // identical byte and UTF-16 lengths. TextKit needs the exact order.
        let native = "中文🍎 e\u{301}\u{327}\r\n"
        for text in [native, "中文🍎 e\u{327}\u{301}\r\n", "中文🍎 é\u{327}\n", "", native + "x"] {
            let backing = NSMutableAttributedString(string: text)
            let expected = Array(native.utf8) == Array(text.utf8)
            XCTAssertEqual(native.isLiterallyEqual(to: text), expected)
            XCTAssertEqual(native.isLiterallyEqual(to: backing.string), expected)
            XCTAssertEqual(backing.string.isLiterallyEqual(to: native), expected)
        }
    }

    func testSyntaxOptionsToggleInlineMath() {
        var options = MarkdownSyntaxOptions.default
        options.inlineMath = false
        let spans = MarkdownParser(syntaxOptions: options).parseInlineSpans("an $x^2$ formula")
        XCTAssertFalse(spans.contains { $0.kind == .inlineMath })
    }
}

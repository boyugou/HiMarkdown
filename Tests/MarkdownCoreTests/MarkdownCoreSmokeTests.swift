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
            if case let .taskListItem(isCompleted, _) = block.kind { return isCompleted }
            return nil
        }
        XCTAssertEqual(completed, [true, false])
    }

    func testNumberedTasksShareListGeometryAndPreserveUTF16Source() throws {
        let source = "9) [ ] 样本 🪨\r\n10)   [X] **Pack**\r\n11) [ ]broken\r\n12) [ ]"
        let text = source as NSString
        let parsed = MarkdownParser().parse(source)
        let items = parsed.blocks.filter { $0.kind != .blank }
        XCTAssertEqual(items.map(\.kind), [
            .taskListItem(isCompleted: false, isOrdered: true),
            .taskListItem(isCompleted: true, isOrdered: true),
            .orderedListItem,
            .taskListItem(isCompleted: false, isOrdered: true)
        ])
        guard items.count == 4 else { return }
        let second = try XCTUnwrap(MarkdownTaskListMarker(in: text, line: items[1].sourceRange))
        XCTAssertEqual(text.substring(with: try XCTUnwrap(second.list.numberRange)), "10")
        XCTAssertEqual(text.substring(with: second.stateRange), "X")
        XCTAssertEqual(text.substring(with: items[0].contentRange), "样本 🪨")
        XCTAssertEqual(text.substring(with: items[1].contentRange), "**Pack**")
        XCTAssertEqual(items[3].contentRange.length, 0)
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

    /// Half of an emoji is not a character for the system's searches. An edit or another program
    /// can leave one behind a space in a link's address.
    func testHalfAnEmojiInALinkAddressKeepsTheLink() throws {
        let units: [unichar] = Array("[a]( ".utf16) + [0xDE00] + Array(")".utf16)
        let source = NSString(characters: units, length: units.count) as String
        let link = try XCTUnwrap(
            MarkdownParser().parse(source).spans
                .first { if case .link = $0.kind { true } else { false } }
        )
        XCTAssertEqual(link.linkDestinationRange, NSRange(location: 5, length: 1))
    }
}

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

    func testInlineTagsPairWithTheNearestOpenTag() {
        func tags(_ source: String) -> [String] {
            MarkdownParser().parse(source).spans.compactMap { span in
                guard case .htmlInlineTag = span.kind else { return nil }
                return (source as NSString).substring(with: span.contentRange)
            }
        }
        XCTAssertEqual(tags("<kbd><kbd>Ctrl</kbd>+<KBD>S</KBD></kbd>"), ["<kbd>Ctrl</kbd>+<KBD>S</KBD>", "Ctrl", "S"])
        XCTAssertEqual(tags("<kbd>a <kbd>b\nc</kbd> d"), ["b\nc"])
        XCTAssertEqual(tags("<kbd>a<sub>b</kbd>c</sub>"), ["a<sub>b"])
        XCTAssertEqual(tags("a</kbd> <kbd>b\n\n</kbd> <kbd></kbd>"), [""])
        XCTAssertEqual(tags("`<kbd>` <kbd>a</kbd> \\<kbd>b</kbd>"), ["a"])
    }

    func testManyInlineTagsTakeLinearTime() {
        let count = 20000
        let opening = String(repeating: "<kbd>", count: count), closing = String(repeating: "</kbd>", count: count)
        let start = Date()
        XCTAssertTrue(MarkdownParser().parseInlineSpans(opening).isEmpty)
        XCTAssertTrue(MarkdownParser().parseInlineSpans(closing).isEmpty)
        XCTAssertEqual(MarkdownParser().parseInlineSpans(opening + "x" + closing).count, 16)
        // Quadratic work took 17 seconds and more for each in a release build.
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    /// Half of an emoji is not a character for the system's searches. An edit or another program
    /// can leave one behind a space in a link's address.
    /// Foundation finds the dash of such a cell from the front and not from the back.
    func testHalfAnEmojiInATableCellIsKept() {
        let half = NSString(characters: [0x2D, 0xD83D], length: 2) as String
        let row = MarkdownTableRow("| \(half) | b |")
        XCTAssertEqual(row.cellRanges, [NSRange(location: 1, length: 4), NSRange(location: 6, length: 3)])
        XCTAssertEqual(row.contentRange(column: 0), NSRange(location: 2, length: 2))
        XCTAssertEqual(row.contentRange(column: 1), NSRange(location: 7, length: 1))
    }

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

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownAlertParsingTests: XCTestCase {
    private func alertBlocks(in source: String) -> [MarkdownBlock] {
        MarkdownParser().parse(source).blocks.filter {
            if case .alert = $0.kind { return true }
            return false
        }
    }

    func testParsesSingleLineAlertWithBody() {
        let source = "> [!NOTE]\n> Body"
        let alerts = alertBlocks(in: source)

        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].kind, .alert(kind: .note))
        XCTAssertEqual(alerts[0].markupRange, NSRange(location: 0, length: 9))
        XCTAssertEqual(alerts[0].contentRange, NSRange(location: 10, length: 6))
        XCTAssertEqual(alerts[0].sourceRange, NSRange(location: 0, length: 16))
    }

    func testParsesAllFiveAlertKinds() {
        let sources: [(String, MarkdownBlock.AlertKind)] = [
            ("> [!NOTE]\n> body", .note),
            ("> [!TIP]\n> body", .tip),
            ("> [!IMPORTANT]\n> body", .important),
            ("> [!WARNING]\n> body", .warning),
            ("> [!CAUTION]\n> body", .caution)
        ]
        for (source, expected) in sources {
            let alerts = alertBlocks(in: source)
            XCTAssertEqual(alerts.count, 1, "source: \(source)")
            XCTAssertEqual(alerts[0].kind, .alert(kind: expected), "source: \(source)")
        }
    }

    func testParsesMultiLineAlertBody() {
        let source = "> [!WARNING]\n> line one\n> line two"
        let alerts = alertBlocks(in: source)

        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].kind, .alert(kind: .warning))
        XCTAssertEqual(alerts[0].sourceRange, NSRange(location: 0, length: (source as NSString).length))
    }

    func testParsesCaseInsensitiveAlertType() {
        let lowercase = alertBlocks(in: "> [!note]\n> b")
        XCTAssertEqual(lowercase.first?.kind, .alert(kind: .note))

        let mixed = alertBlocks(in: "> [!Warning]\n> b")
        XCTAssertEqual(mixed.first?.kind, .alert(kind: .warning))
    }

    func testRegularBlockquoteIsNotAlert() {
        let source = "> Just a quote\n> Second line"
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(alertBlocks(in: source).isEmpty)
        XCTAssertTrue(document.blocks.contains { $0.kind == .quote })
    }

    func testAlertEndsAtFirstNonQuoteLine() {
        let source = "> [!TIP]\n> inside\n\nparagraph"
        let alerts = alertBlocks(in: source)

        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].kind, .alert(kind: .tip))
        let alertEnd = alerts[0].sourceRange.location + alerts[0].sourceRange.length
        let nsSource = source as NSString
        XCTAssertLessThanOrEqual(alertEnd, nsSource.range(of: "\n\nparagraph").location)
    }

    func testAlertEndsWhereCodeOrMathInterruptsTheQuote() {
        for interruption in ["$$\nx = 1\n$$", "```\ncode\n```"] {
            let source = "> [!TIP]\n> inside\n\(interruption)\n> after"
            let alerts = alertBlocks(in: source)
            XCTAssertEqual(alerts.count, 1, interruption)
            XCTAssertEqual(
                alerts.first?.sourceRange, (source as NSString).range(of: "> [!TIP]\n> inside"), interruption
            )
        }
    }

    func testTrailingTextOnMarkerLineIsNotAlert() {
        let source = "> [!NOTE] extra\n> body"
        XCTAssertTrue(alertBlocks(in: source).isEmpty)
    }
}

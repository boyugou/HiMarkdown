import XCTest
import MarkdownCore
@testable import MarkdownRender

/// An ordered list marker is one to nine ASCII digits followed by `.` or `)`.
/// Full-width digits, circled numbers, and other Unicode numerals are ordinary
/// text, as is a run longer than nine digits.
final class MarkdownOrderedMarkerTests: XCTestCase {
    private func kinds(_ source: String) -> [MarkdownBlock.Kind] {
        MarkdownParser().parse(source).blocks
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
            .map(\.kind)
    }

    func testNineDigitMarkerIsAListItem() {
        XCTAssertEqual(kinds("123456789. ok"), [.orderedListItem])
    }

    func testTenDigitMarkerIsPlainText() {
        XCTAssertEqual(kinds("1234567890. not ok"), [.paragraph])
    }

    func testFullWidthDigitIsPlainText() {
        XCTAssertEqual(kinds("\u{FF11}. a full-width one"), [.paragraph])
        XCTAssertEqual(kinds("\u{FF11}\u{FF12}) two of them"), [.paragraph])
    }

    func testCircledAndArabicIndicNumeralsArePlainText() {
        XCTAssertEqual(kinds("\u{2460}. circled one"), [.paragraph])
        XCTAssertEqual(kinds("\u{0661}. arabic-indic one"), [.paragraph])
    }

    func testAsciiMarkersStillWork() {
        XCTAssertEqual(kinds("1. one\n2) two"), [.orderedListItem, .orderedListItem])
    }
}

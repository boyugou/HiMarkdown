import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageSizeTests: XCTestCase {
    func testWidthAndHeight() {
        let size = MarkdownImageSize.parse(title: "=200x100")
        XCTAssertEqual(size?.width, 200)
        XCTAssertEqual(size?.height, 100)
    }

    func testWidthOnly() {
        let size = MarkdownImageSize.parse(title: "=200x")
        XCTAssertEqual(size?.width, 200)
        XCTAssertNil(size?.height)
    }

    func testHeightOnly() {
        let size = MarkdownImageSize.parse(title: "=x100")
        XCTAssertNil(size?.width)
        XCTAssertEqual(size?.height, 100)
    }

    func testRealTitleIsNotASize() {
        XCTAssertNil(MarkdownImageSize.parse(title: "A photo of the lake"))
        XCTAssertNil(MarkdownImageSize.parse(title: "x marks the spot"))
        XCTAssertNil(MarkdownImageSize.parse(title: nil))
        XCTAssertNil(MarkdownImageSize.parse(title: "=x"))
        XCTAssertNil(MarkdownImageSize.parse(title: "=abc x def"))
    }

    func testRejectsNonFiniteNegativeAndHexDimensions() {
        // `Double(_:)` would accept these and feed NaN/∞/negative geometry into
        // the image glyph's CGRect, corrupting TextKit layout.
        XCTAssertNil(MarkdownImageSize.parse(title: "=infx100"))
        XCTAssertNil(MarkdownImageSize.parse(title: "=nanx100"))
        XCTAssertNil(MarkdownImageSize.parse(title: "=100xinf"))
        XCTAssertNil(MarkdownImageSize.parse(title: "=-5x-5"))
        XCTAssertNil(MarkdownImageSize.parse(title: "=0x10"))   // hex 0x10, and 0 width
        XCTAssertNil(MarkdownImageSize.parse(title: "=0x0"))    // zero dimensions
        // A genuine size still parses.
        let size = MarkdownImageSize.parse(title: "=200x100")
        XCTAssertEqual(size?.width, 200)
        XCTAssertEqual(size?.height, 100)
    }
}

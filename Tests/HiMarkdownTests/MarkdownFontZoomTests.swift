import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownFontZoomTests: XCTestCase {
    func testZoomInIncreasesSize() {
        XCTAssertEqual(MarkdownFontZoom.zoomed(17, magnification: 0.2), 20.4, accuracy: 0.001)
    }

    func testZoomOutDecreasesSize() {
        XCTAssertEqual(MarkdownFontZoom.zoomed(20, magnification: -0.1), 18.0, accuracy: 0.001)
    }

    func testClampsToUpperBound() {
        XCTAssertEqual(MarkdownFontZoom.zoomed(27, magnification: 0.9), MarkdownFontZoom.range.upperBound)
    }

    func testClampsToLowerBound() {
        XCTAssertEqual(MarkdownFontZoom.zoomed(14, magnification: -0.9), MarkdownFontZoom.range.lowerBound)
    }

    func testSteppedRespectsBounds() {
        XCTAssertEqual(MarkdownFontZoom.stepped(17, by: 1), 18)
        XCTAssertEqual(MarkdownFontZoom.stepped(28, by: 5), MarkdownFontZoom.range.upperBound)
        XCTAssertEqual(MarkdownFontZoom.stepped(13, by: -5), MarkdownFontZoom.range.lowerBound)
    }

    func testScrollMagnificationZoomsInOnPositiveDelta() {
        XCTAssertGreaterThan(MarkdownFontZoom.scrollMagnification(deltaY: 10), 0)
        XCTAssertLessThan(MarkdownFontZoom.scrollMagnification(deltaY: -10), 0)
    }

    func testScrollMagnificationIsClampedForFastScroll() {
        // A high-velocity trackpad event must not jump the size in one step.
        XCTAssertEqual(MarkdownFontZoom.scrollMagnification(deltaY: 500), 0.1, accuracy: 0.0001)
        XCTAssertEqual(MarkdownFontZoom.scrollMagnification(deltaY: -500), -0.1, accuracy: 0.0001)
    }

}

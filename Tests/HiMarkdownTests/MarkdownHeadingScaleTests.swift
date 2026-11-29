import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownHeadingScaleTests: XCTestCase {
    func testDefaultBodySizeReproducesEstablishedHeadingSizes() {
        let body = 17.0
        XCTAssertEqual(MarkdownHeadingScale.fontSize(forLevel: 1, bodyFontSize: body), 32)
        XCTAssertEqual(MarkdownHeadingScale.fontSize(forLevel: 2, bodyFontSize: body), 26)
        XCTAssertEqual(MarkdownHeadingScale.fontSize(forLevel: 3, bodyFontSize: body), 21)
        XCTAssertEqual(MarkdownHeadingScale.fontSize(forLevel: 4, bodyFontSize: body), 18)
        XCTAssertEqual(MarkdownHeadingScale.fontSize(forLevel: 5, bodyFontSize: body), 16)
        XCTAssertEqual(MarkdownHeadingScale.fontSize(forLevel: 6, bodyFontSize: body), 14)
    }

    func testSizesScaleMonotonicallyAtEveryBodySize() {
        for body in stride(from: 13.0, through: 28.0, by: 1.0) {
            let sizes = (1...6).map { MarkdownHeadingScale.fontSize(forLevel: $0, bodyFontSize: body) }
            for i in 1..<sizes.count {
                XCTAssertGreaterThan(sizes[i - 1], sizes[i], "levels must strictly decrease at body \(body)")
            }
            // H1–H4 must stay at or above body so they never invert.
            XCTAssertGreaterThanOrEqual(sizes[3], CGFloat(body), "H4 must be >= body at \(body)")
        }
    }

    func testOutOfRangeLevelFallsBackToH6Ratio() {
        let body = 17.0
        XCTAssertEqual(
            MarkdownHeadingScale.fontSize(forLevel: 9, bodyFontSize: body),
            MarkdownHeadingScale.fontSize(forLevel: 6, bodyFontSize: body)
        )
    }
}

import XCTest
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownCheckboxImageCacheTests: XCTestCase {
    func testRepeatedCallsReturnTheSameCachedInstance() {
        let first = MarkdownCheckboxImageCache.image(isChecked: false, pointSize: 12, color: .labelColor)
        let second = MarkdownCheckboxImageCache.image(isChecked: false, pointSize: 12, color: .labelColor)
        let firstImage = try? XCTUnwrap(first)
        XCTAssertNotNil(firstImage)
        // The cache must hand back the very same image object, not a fresh render.
        XCTAssertTrue(first === second)
    }

    func testSubPointSizeDifferencesShareOneImage() {
        let a = MarkdownCheckboxImageCache.image(isChecked: true, pointSize: 14.1, color: .labelColor)
        let b = MarkdownCheckboxImageCache.image(isChecked: true, pointSize: 13.9, color: .labelColor)
        XCTAssertTrue(a === b, "point sizes that round to the same integer reuse one image")
    }

    func testCheckedStateAndColorAreDistinctKeys() {
        let unchecked = MarkdownCheckboxImageCache.image(isChecked: false, pointSize: 16, color: .labelColor)
        let checked = MarkdownCheckboxImageCache.image(isChecked: true, pointSize: 16, color: .labelColor)
        let red = MarkdownCheckboxImageCache.image(isChecked: true, pointSize: 16, color: .systemRed)
        XCTAssertFalse(unchecked === checked)
        XCTAssertFalse(checked === red)
    }
}

import Foundation
import XCTest

@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownOutlineActiveItemTests: XCTestCase {
    private func item(level: Int, title: String, location: Int) -> MarkdownOutlineItem {
        MarkdownOutlineItem(
            level: level,
            title: title,
            sourceRange: NSRange(location: location, length: 1)
        )
    }

    func testNoItemsReturnsNil() {
        XCTAssertNil(MarkdownOutlineActiveItem.activeItemIndex(items: [], caretLocation: 5))
    }

    func testCaretBeforeFirstHeadingReturnsNil() {
        let items = [item(level: 1, title: "One", location: 10)]
        XCTAssertNil(MarkdownOutlineActiveItem.activeItemIndex(items: items, caretLocation: 3))
    }

    func testCaretInsideFirstSectionReturnsZero() {
        let items = [
            item(level: 1, title: "One", location: 0),
            item(level: 2, title: "Two", location: 20),
        ]
        XCTAssertEqual(MarkdownOutlineActiveItem.activeItemIndex(items: items, caretLocation: 5), 0)
    }

    func testCaretExactlyAtHeadingStartReturnsThatHeading() {
        let items = [
            item(level: 1, title: "One", location: 0),
            item(level: 2, title: "Two", location: 20),
        ]
        XCTAssertEqual(MarkdownOutlineActiveItem.activeItemIndex(items: items, caretLocation: 20), 1)
    }

    func testCaretDeepInLastSectionReturnsLastIndex() {
        let items = [
            item(level: 1, title: "One", location: 0),
            item(level: 2, title: "Two", location: 20),
            item(level: 3, title: "Three", location: 40),
        ]
        XCTAssertEqual(MarkdownOutlineActiveItem.activeItemIndex(items: items, caretLocation: 100), 2)
    }

    func testCaretBetweenSecondAndThirdHeadingReturnsSecondIndex() {
        let items = [
            item(level: 1, title: "One", location: 0),
            item(level: 2, title: "Two", location: 20),
            item(level: 3, title: "Three", location: 40),
        ]
        XCTAssertEqual(MarkdownOutlineActiveItem.activeItemIndex(items: items, caretLocation: 30), 1)
    }

    func testLargeOutlineStillFindsLastHeadingBeforeCaret() {
        let items = (0..<10_000).map { index in
            item(level: 2, title: "Heading \(index)", location: index * 10)
        }

        XCTAssertEqual(MarkdownOutlineActiveItem.activeItemIndex(items: items, caretLocation: 98_765), 9_876)
    }
}

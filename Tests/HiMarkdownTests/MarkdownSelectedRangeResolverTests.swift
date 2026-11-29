import Foundation
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSelectedRangeResolverTests: XCTestCase {
    func testReturnsOnlyValidSingleRange() {
        let range = NSRange(location: 2, length: 1)

        XCTAssertEqual(
            MarkdownSelectedRangeResolver.singleRange(from: [range], sourceLength: 5),
            range
        )
    }

    func testRejectsMultipleRanges() {
        XCTAssertNil(MarkdownSelectedRangeResolver.singleRange(
            from: [
                NSRange(location: 0, length: 0),
                NSRange(location: 1, length: 0)
            ],
            sourceLength: 5
        ))
    }

    func testRejectsOutOfBoundsRanges() {
        XCTAssertNil(MarkdownSelectedRangeResolver.singleRange(
            from: [NSRange(location: 6, length: 0)],
            sourceLength: 5
        ))
        XCTAssertNil(MarkdownSelectedRangeResolver.singleRange(
            from: [NSRange(location: 0, length: -1)],
            sourceLength: 5
        ))
        XCTAssertNil(MarkdownSelectedRangeResolver.singleRange(
            from: [NSRange(location: NSNotFound, length: 0)],
            sourceLength: 5
        ))
    }

    func testClampsRangesToSourceLength() {
        XCTAssertEqual(
            MarkdownSelectedRangeResolver.clampedRanges(
                from: [
                    NSRange(location: -2, length: 3),
                    NSRange(location: 3, length: 10),
                    NSRange(location: 99, length: 2)
                ],
                sourceLength: 5
            ),
            [
                NSRange(location: 0, length: 3),
                NSRange(location: 3, length: 2),
                NSRange(location: 5, length: 0)
            ]
        )
    }

    func testClampedRangesDropInvalidRangesAndFallbackToEndCaret() {
        XCTAssertEqual(
            MarkdownSelectedRangeResolver.clampedRanges(
                from: [
                    NSRange(location: NSNotFound, length: 0),
                    NSRange(location: 0, length: -1)
                ],
                sourceLength: 5
            ),
            [NSRange(location: 5, length: 0)]
        )
    }

    func testNotificationLocationUsesFirstClampedRange() {
        XCTAssertEqual(
            MarkdownSelectedRangeResolver.notificationLocation(
                from: [
                    NSRange(location: 9, length: 0),
                    NSRange(location: 2, length: 1)
                ],
                sourceLength: 5
            ),
            5
        )
    }

    func testNotificationLocationFallsBackToEndForInvalidRanges() {
        XCTAssertEqual(
            MarkdownSelectedRangeResolver.notificationLocation(
                from: [
                    NSRange(location: NSNotFound, length: 0),
                    NSRange(location: 0, length: -1)
                ],
                sourceLength: 5
            ),
            5
        )
    }
}

import XCTest
@testable import EditorKit

/// Unit coverage of the generic range-splice primitive that backs the editor's
/// incremental derived-state refresh: prefix ranges carry over, suffix ranges
/// shift by the edit delta, in-slice ranges are replaced, and a range straddling
/// a slice boundary aborts the splice so the caller recomputes in full.
final class MarkdownDerivedRangeSpliceTests: XCTestCase {
    private func splice(
        prior: [(Int, Int)], windowRanges: [(Int, Int)],
        window: (Int, Int), lengthDelta: Int, coalesce: Bool = false
    ) -> [(Int, Int)]? {
        MarkdownDerivedRangeSplice.splice(
            prior: prior.map { NSRange(location: $0.0, length: $0.1) },
            windowRanges: windowRanges.map { NSRange(location: $0.0, length: $0.1) },
            window: NSRange(location: window.0, length: window.1),
            lengthDelta: lengthDelta, coalesce: coalesce
        )?.map { ($0.location, $0.length) }
    }

    func testPrefixKeptWindowReplacedSuffixShifted() {
        // prior [0,5) [10,13) [20,24); slice window [8,16) after a +2 insert
        // (pre-edit slice [8,14)); [10,13) is inside and dropped.
        let result = splice(
            prior: [(0, 5), (10, 3), (20, 4)],
            windowRanges: [(9, 2)],
            window: (8, 8), lengthDelta: 2
        )
        XCTAssertEqual(
            result.map { $0.map { [$0.0, $0.1] } },
            [[0, 5], [9, 2], [22, 4]]
        )
    }

    func testEmptyWindowRangesLeavesPrefixAndShiftedSuffix() {
        let result = splice(
            prior: [(0, 4), (30, 6)],
            windowRanges: [],
            window: (10, 5), lengthDelta: -3 // deletion: pre-edit slice [10,18)
        )
        XCTAssertEqual(result.map { $0.map { [$0.0, $0.1] } }, [[0, 4], [27, 6]])
    }

    func testStraddleLowBoundaryAborts() {
        XCTAssertNil(splice(
            prior: [(6, 4)], windowRanges: [], window: (8, 8), lengthDelta: 2
        ))
    }

    func testStraddleHighBoundaryAborts() {
        // pre-edit slice [8,14); [12,5)=[12,17) crosses the high bound.
        XCTAssertNil(splice(
            prior: [(12, 5)], windowRanges: [], window: (8, 8), lengthDelta: 2
        ))
    }

    func testRangeSpanningWholeSliceAborts() {
        XCTAssertNil(splice(
            prior: [(0, 40)], windowRanges: [], window: (8, 8), lengthDelta: 2
        ))
    }

    func testCoalesceMergesAcrossPrefixSeam() {
        // prefix ends exactly at the low bound; a window range starts there.
        let result = splice(
            prior: [(0, 8)], windowRanges: [(8, 3)],
            window: (8, 4), lengthDelta: 0, coalesce: true
        )
        XCTAssertEqual(result.map { $0.map { [$0.0, $0.1] } }, [[0, 11]])
    }

    func testCoalesceMergesAcrossSuffixSeam() {
        // window range abuts the (shifted) suffix range: [8,12) then suffix
        // [12,4)->[12,16), which coalesce to [8,8)=[8,16).
        let result = splice(
            prior: [(12, 4)], windowRanges: [(8, 4)],
            window: (8, 4), lengthDelta: 0, coalesce: true
        )
        XCTAssertEqual(result.map { $0.map { [$0.0, $0.1] } }, [[8, 8]])
    }

    func testNoCoalesceKeepsAdjacentSeparate() {
        let result = splice(
            prior: [(0, 8)], windowRanges: [(8, 3)],
            window: (8, 4), lengthDelta: 0, coalesce: false
        )
        XCTAssertEqual(result.map { $0.map { [$0.0, $0.1] } }, [[0, 8], [8, 3]])
    }

    func testRangeAtSliceStartIsDroppedNotDuplicated() {
        // A prior range starting exactly at the low bound and ending within the
        // slice is "inside" and must be replaced, not kept as prefix.
        let result = splice(
            prior: [(8, 3)], windowRanges: [(8, 5)],
            window: (8, 8), lengthDelta: 0
        )
        XCTAssertEqual(result.map { $0.map { [$0.0, $0.1] } }, [[8, 5]])
    }
}

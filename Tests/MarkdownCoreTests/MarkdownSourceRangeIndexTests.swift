import XCTest
@testable import MarkdownCore

final class MarkdownSourceRangeIndexTests: XCTestCase {
    func testFindsAnEnclosingRangeBeforeShorterNeighbors() {
        let ranges = [NSRange(location: 0, length: 100), NSRange(location: 2, length: 3),
                      NSRange(location: 8, length: 2), NSRange(location: 95, length: 2)]
        let index = MarkdownSourceRangeIndex(sourceOrderedRanges: ranges)
        XCTAssertTrue(index.candidateIndices(touching: NSRange(location: 70, length: 2)).contains(0))
        assertMatchesLinearScan(ranges, query: NSRange(location: 70, length: 2))
    }

    func testKeepsTouchingEndpointsEmptyRangesAndDuplicateStarts() {
        let ranges = [NSRange(location: 0, length: 5), NSRange(location: 5, length: 0),
                      NSRange(location: 5, length: 4), NSRange(location: 9, length: 0)]
        for query in [NSRange(location: 5, length: 0), NSRange(location: 5, length: 4),
                      NSRange(location: 9, length: 0)] {
            assertMatchesLinearScan(ranges, query: query)
        }
    }

    func testExcludesUnrelatedPrefixInALongDocument() {
        let ranges = (0..<10_000).map { NSRange(location: $0 * 10, length: 5) }
        let candidates = MarkdownSourceRangeIndex(sourceOrderedRanges: ranges)
            .candidateIndices(touching: NSRange(location: 99_552, length: 2))
        XCTAssertEqual(Array(candidates), [9_955])
    }

    func testEmptyAndOutOfDocumentQueries() {
        XCTAssertTrue(MarkdownSourceRangeIndex(sourceOrderedRanges: []).candidateIndices(touching: .init(
            location: 0,
            length: 0
        )).isEmpty)
        let index = MarkdownSourceRangeIndex(sourceOrderedRanges: [.init(location: 5, length: 2)])
        for query in [NSRange(location: 0, length: 3), NSRange(location: 8, length: 0),
                      NSRange(location: NSNotFound, length: 0)] {
            XCTAssertTrue(index.candidateIndices(touching: query).isEmpty)
        }
    }

    func testRandomOverlapsMatchLinearScan() {
        var seed: UInt64 = 0x5A173D
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Int((seed >> 32) % UInt64(bound))
        }
        let ranges = (0..<500).map { _ in NSRange(location: next(10_000), length: next(2_000)) }
            .sorted { $0.location < $1.location }
        for _ in 0..<500 {
            assertMatchesLinearScan(ranges, query: NSRange(location: next(12_000), length: next(100)))
        }
    }

    private func assertMatchesLinearScan(
        _ ranges: [NSRange],
        query: NSRange,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        func touches(_ range: NSRange) -> Bool {
            range.location <= NSMaxRange(query) && query.location <= NSMaxRange(range)
        }
        let expected = ranges.indices.filter { touches(ranges[$0]) }
        let actual = MarkdownSourceRangeIndex(sourceOrderedRanges: ranges)
            .candidateIndices(touching: query).filter { touches(ranges[$0]) }
        XCTAssertEqual(actual, expected, file: file, line: line)
    }
}

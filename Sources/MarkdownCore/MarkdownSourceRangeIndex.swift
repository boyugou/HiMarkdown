import Foundation

/// A reusable window lookup over ranges sorted by start location. The prefix
/// maximum retains enclosing blocks/spans even when shorter ranges follow them.
/// Build once per parse and share it across restricted rendering passes.
public struct MarkdownSourceRangeIndex: Sendable {
    private let locations: [Int]
    private let maximumEnds: [Int]

    /// Ranges must be valid source coordinates in nondecreasing start order.
    /// Candidate indices refer to this exact ordering and parse generation.
    public init(sourceOrderedRanges: [NSRange]) {
        var locations: [Int] = []
        var maximumEnds: [Int] = []
        locations.reserveCapacity(sourceOrderedRanges.count)
        maximumEnds.reserveCapacity(sourceOrderedRanges.count)
        var maximumEnd = Int.min
        for range in sourceOrderedRanges {
            locations.append(range.location)
            maximumEnd = max(maximumEnd, NSMaxRange(range))
            maximumEnds.append(maximumEnd)
        }
        self.locations = locations
        self.maximumEnds = maximumEnds
    }

    /// Returns a candidate interval in O(log n), including touching endpoints
    /// and zero-length ranges. Callers still filter exact intersections: an
    /// enclosing range can keep unrelated shorter ranges inside this interval.
    public func candidateIndices(touching range: NSRange) -> Range<Int> {
        guard range.location != NSNotFound, !locations.isEmpty else { return 0..<0 }
        let end = NSMaxRange(range)
        var lower = 0
        var upper = locations.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if locations[middle] <= end { lower = middle + 1 } else { upper = middle }
        }
        let candidateEnd = lower
        lower = 0
        upper = candidateEnd
        while lower < upper {
            let middle = (lower + upper) / 2
            if maximumEnds[middle] < range.location { lower = middle + 1 } else { upper = middle }
        }
        return lower..<candidateEnd
    }
}

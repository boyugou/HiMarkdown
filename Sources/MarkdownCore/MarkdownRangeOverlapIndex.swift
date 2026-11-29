import Foundation

/// Answers "does this range overlap any of a fixed set of ranges?" in
/// O(log n) per query after an O(n log n) build, replacing repeated linear
/// scans that made block parsing O(blocks * excludedRanges).
///
/// The set is sorted by start location and annotated with a running maximum
/// end position. A query range `[qLoc, qEnd)` overlaps some stored range when,
/// among all stored ranges that start before `qEnd` (a prefix of the sorted
/// array), the largest end position exceeds `qLoc`. Overlap matches
/// `NSIntersectionRange(_:_:).length > 0`: empty ranges never overlap.
public struct MarkdownRangeOverlapIndex {
    private let locations: [Int]
    private let prefixMaxEnd: [Int]

    public init(_ ranges: [NSRange]) {
        let sorted = ranges
            .filter { $0.length > 0 }
            .sorted { $0.location < $1.location }
        var locs: [Int] = []
        locs.reserveCapacity(sorted.count)
        var prefix: [Int] = []
        prefix.reserveCapacity(sorted.count)
        var runningMaxEnd = Int.min
        for range in sorted {
            locs.append(range.location)
            runningMaxEnd = max(runningMaxEnd, range.location + range.length)
            prefix.append(runningMaxEnd)
        }
        locations = locs
        prefixMaxEnd = prefix
    }

    public var isEmpty: Bool { locations.isEmpty }

    public func intersects(_ range: NSRange) -> Bool {
        guard !locations.isEmpty, range.length > 0 else { return false }
        let queryStart = range.location
        let queryEnd = range.location + range.length

        // Number of stored ranges whose start is strictly less than queryEnd.
        var low = 0
        var high = locations.count
        while low < high {
            let mid = (low + high) / 2
            if locations[mid] < queryEnd {
                low = mid + 1
            } else {
                high = mid
            }
        }

        guard low > 0 else { return false }
        return prefixMaxEnd[low - 1] > queryStart
    }
}

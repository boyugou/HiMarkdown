import Foundation

extension MarkdownRTFExporter.Renderer {
    /// Spans fully contained in `range`, optionally excluding one. `spans` is
    /// sorted by start location, so the contained spans form a window found by
    /// binary search and walked forward, keeping inline rendering linear in the
    /// block's span count rather than the whole document's.
    func spansContained(_ spans: [MarkdownSpan], in range: NSRange, excluding: MarkdownSpan?) -> [MarkdownSpan] {
        let rangeEnd = range.location + range.length
        var result: [MarkdownSpan] = []
        var index = firstSpanIndex(spans, withLocationAtLeast: range.location)
        while index < spans.count, spans[index].sourceRange.location < rangeEnd {
            let span = spans[index]
            if contains(range, span.sourceRange),
               !(excluding.map { $0.sourceRange == span.sourceRange } ?? false) {
                result.append(span)
            }
            index += 1
        }
        return result
    }

    /// The top-level spans among `containedSpans` (those not strictly contained
    /// in another), in location order, via an O(n log n) sweep.
    func topLevelSpans(_ containedSpans: [MarkdownSpan]) -> [MarkdownSpan] {
        guard containedSpans.count > 1 else { return containedSpans }
        let sorted = containedSpans.sorted {
            let l = $0.sourceRange, r = $1.sourceRange
            if l.location != r.location { return l.location < r.location }
            return (l.location + l.length) > (r.location + r.length)
        }
        var result: [MarkdownSpan] = []
        var maxEndBeforeGroup = Int.min
        var groupLocation = Int.min
        var groupMaxEnd = Int.min
        for span in sorted {
            let location = span.sourceRange.location
            let end = location + span.sourceRange.length
            if location != groupLocation {
                maxEndBeforeGroup = max(maxEndBeforeGroup, groupMaxEnd)
                groupLocation = location
                groupMaxEnd = Int.min
            }
            if !(maxEndBeforeGroup >= end || groupMaxEnd > end) {
                result.append(span)
            }
            groupMaxEnd = max(groupMaxEnd, end)
        }
        return result
    }

    func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
        inner.location >= outer.location &&
            (inner.location + inner.length) <= (outer.location + outer.length)
    }

    /// Index of the first span whose start location is `>= location`, via binary
    /// search over the location-sorted `spans`.
    private func firstSpanIndex(_ spans: [MarkdownSpan], withLocationAtLeast location: Int) -> Int {
        var low = 0
        var high = spans.count
        while low < high {
            let mid = (low + high) / 2
            if spans[mid].sourceRange.location < location {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }
}

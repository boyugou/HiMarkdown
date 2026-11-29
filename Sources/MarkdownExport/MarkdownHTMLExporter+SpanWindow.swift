import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    /// Spans fully contained in `range`, optionally excluding one (an autolink
    /// rendering its own inside).
    ///
    /// `spans` is sorted by start location, so every span contained in `range`
    /// starts within `[range.location, range end)`. Binary-searching that
    /// window and walking it forward replaces a full-document scan per call;
    /// the scan made `renderInline` — and thus export — O(blocks × spans)
    /// (~26 s on a 5 MB document).
    func spansContained(in range: NSRange, excluding: MarkdownSpan?) -> [MarkdownSpan] {
        let rangeEnd = range.location + range.length
        var result: [MarkdownSpan] = []
        var index = firstSpanIndex(withLocationAtLeast: range.location)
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
    /// in another), in location order. An O(n log n) sweep replacing the naive
    /// O(n²) pairwise containment check, which made rendering a paragraph with
    /// thousands of sibling inline spans (e.g. `a*a*a*…`) quadratic — ~7 s for a
    /// 40 KB line. Matches the pairwise filter's semantics, including keeping
    /// exact-duplicate ranges (neither strictly contains the other).
    func topLevelSpans(_ containedSpans: [MarkdownSpan]) -> [MarkdownSpan] {
        guard containedSpans.count > 1 else { return containedSpans }
        // Location ascending, then end descending so a longer span at the same
        // start is seen before the shorter ones it contains.
        let sorted = containedSpans.sorted {
            let l = $0.sourceRange, r = $1.sourceRange
            if l.location != r.location { return l.location < r.location }
            return (l.location + l.length) > (r.location + r.length)
        }
        var result: [MarkdownSpan] = []
        var maxEndBeforeGroup = Int.min   // max end among spans starting strictly earlier
        var groupLocation = Int.min
        var groupMaxEnd = Int.min         // max end among spans at the current start
        for span in sorted {
            let location = span.sourceRange.location
            let end = location + span.sourceRange.length
            if location != groupLocation {
                maxEndBeforeGroup = max(maxEndBeforeGroup, groupMaxEnd)
                groupLocation = location
                groupMaxEnd = Int.min
            }
            // Contained iff an earlier-starting span reaches past this end, or a
            // same-start span is strictly longer.
            if !(maxEndBeforeGroup >= end || groupMaxEnd > end) {
                result.append(span)
            }
            groupMaxEnd = max(groupMaxEnd, end)
        }
        return result
    }

    /// Index of the first span whose start location is `>= location`, via binary
    /// search over the location-sorted `spans`.
    private func firstSpanIndex(withLocationAtLeast location: Int) -> Int {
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

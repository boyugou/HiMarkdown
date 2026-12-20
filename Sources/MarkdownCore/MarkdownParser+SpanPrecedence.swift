import Foundation

extension MarkdownParser {
    /// Removes spans that cross a tighter delimiter. An outer span can always
    /// enclose a tighter one. Link labels may contain styled text, while code
    /// is literal even for inline extensions such as emoji shortcodes.
    func removingSpansOverlapping(
        tighter isTighter: (MarkdownSpan.Kind) -> Bool,
        keepInterior: Bool,
        checks: (MarkdownSpan.Kind) -> Bool = { $0.isPairedProseEmphasis },
        in spans: [MarkdownSpan]
    ) -> [MarkdownSpan] {
        let tightRanges = spans.compactMap { isTighter($0.kind) ? $0.sourceRange : nil }
        return filteringOverlaps(in: spans, tighter: tightRanges, keepInterior: keepInterior, checks: checks)
    }

    func filteringOverlaps(
        in spans: [MarkdownSpan],
        tighter ranges: [NSRange],
        keepInterior: Bool,
        checks: (MarkdownSpan.Kind) -> Bool
    ) -> [MarkdownSpan] {
        guard !ranges.isEmpty else { return spans }
        let ordered = ranges.sorted { $0.location < $1.location }
        let index = MarkdownSourceRangeIndex(sourceOrderedRanges: ordered)
        return spans.filter { span in
            guard checks(span.kind) else { return true }
            let range = span.sourceRange
            for tight in ordered[index.candidateIndices(touching: range)]
                where NSIntersectionRange(range, tight).length > 0 {
                let fullyContains = range.location <= tight.location && NSMaxRange(range) >= NSMaxRange(tight)
                let fullyInside = tight.location <= range.location && NSMaxRange(tight) >= NSMaxRange(range)
                if !fullyContains && !(keepInterior && fullyInside) { return false }
            }
            return true
        }
    }
}

import Foundation
import MarkdownCore

/// Answers the math-gate query "is this caret location inside a math region?"
/// in O(log n) per call, replacing the per-keystroke linear scan of every block
/// and span. Math regions are the source ranges of `.mathBlock` /
/// `.mathBlockDelimiter` blocks and `.inlineMath` spans.
///
/// Built once per render from the cached `ParsedMarkdown` (the same parse the
/// linear scan read), so it carries the same one-keystroke-stale guarantee the
/// gate already accepts and needs no separate invalidation.
public struct MarkdownMathRangeIndex {
    private let index: MarkdownRangeOverlapIndex

    public init(
        document: ParsedMarkdown,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil
    ) {
        self.init(sortedRanges: Self.regionRanges(
            blocks: sourceOrderedBlocks ?? document.blocks,
            spans: sourceOrderedSpans ?? document.spans
        ))
    }

    /// Builds the index from math-region ranges already collected and sorted,
    /// so the incremental derived-state splice can rebuild it from a spliced
    /// range list without re-scanning every block and span.
    public init(sortedRanges: [NSRange]) {
        index = MarkdownRangeOverlapIndex(sortedRanges)
    }

    /// The source ranges of `.mathBlock` / `.mathBlockDelimiter` blocks and
    /// `.inlineMath` spans, sorted ascending by location. This is the set of
    /// math regions the index answers over.
    public static func regionRanges(blocks: [MarkdownBlock], spans: [MarkdownSpan]) -> [NSRange] {
        var ranges: [NSRange] = []
        for block in blocks where block.kind == .mathBlock || block.kind == .mathBlockDelimiter {
            ranges.append(block.sourceRange)
        }
        for span in spans where span.kind == .inlineMath {
            ranges.append(span.sourceRange)
        }
        ranges.sort { $0.location < $1.location }
        return ranges
    }

    /// Whether `location`, or the character immediately before it, falls inside a
    /// math region — matching `MarkdownTextViewContainer.locationIsInMath`'s
    /// `NSLocationInRange(location) || NSLocationInRange(location - 1)` test.
    ///
    /// The two single-character probes collapse into one overlap query: at the
    /// document start only `[location, location+1)` applies; elsewhere the
    /// half-open range `[location-1, location+1)` overlaps a stored range exactly
    /// when either probe was inside it (stored math ranges are never empty, so
    /// the empty-range edge cases the linear scan and the overlap index both
    /// reject coincide).
    public func contains(location: Int) -> Bool {
        guard location >= 0 else { return false }
        let query = location > 0
            ? NSRange(location: location - 1, length: 2)
            : NSRange(location: 0, length: 1)
        return index.intersects(query)
    }
}

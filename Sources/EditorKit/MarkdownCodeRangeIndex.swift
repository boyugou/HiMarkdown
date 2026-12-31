import Foundation
import MarkdownCore
import MarkdownRender

/// Sorted, coalesced non-prose ranges for one rendered version. The spell
/// checker and the layout delegate share the same immutable cover.
public struct MarkdownCodeRangeIndex {
    private let sortedRanges: [NSRange]

    public init(
        document: ParsedMarkdown,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil
    ) {
        // Single source of truth for which regions are non-prose; already a
        // sorted, coalesced cover, so no further merge is needed here.
        self.sortedRanges = MarkdownSpellCheckExclusion.ranges(
            in: document,
            sourceOrderedBlocks: sourceOrderedBlocks,
            sourceOrderedSpans: sourceOrderedSpans
        )
    }

    /// Builds the index from a sorted, coalesced exclusion cover already
    /// computed elsewhere (the incremental derived-state splice), so it need
    /// not re-scan every block and span.
    public init(sortedRanges: [NSRange]) {
        self.sortedRanges = sortedRanges
    }

    /// Whether `location` falls inside one of the code regions. Used by the
    /// spell-check layout delegate to drop the misspelling underline per glyph.
    public func contains(location: Int) -> Bool {
        containsEntirely(NSRange(location: location, length: 1))
    }

    /// Whether `range` lies wholly inside one of the code regions.
    /// Empty ranges (length 0) at a region boundary are not considered
    /// inside; the spell checker never returns empty match ranges anyway.
    public func containsEntirely(_ range: NSRange) -> Bool {
        guard range.length > 0, range.location >= 0, range.location != NSNotFound else { return false }
        var lower = 0
        var upper = sortedRanges.count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            let region = sortedRanges[mid]
            if range.location < region.location {
                upper = mid
            } else if range.location >= NSMaxRange(region) {
                lower = mid + 1
            } else {
                return range.length <= NSMaxRange(region) - range.location
            }
        }
        return false
    }
}

import Foundation
import MarkdownCore
import MarkdownRender

/// Sorted, merged collection of source ranges that hold non-prose tokens:
/// fenced code blocks, indented code blocks, math blocks, and inline code /
/// inline-math spans. Used by the spell-check filter to drop spelling and
/// grammar matches that land inside code, where identifiers and function
/// names would otherwise be flagged.
///
/// Built from a single parsed document and discarded — not cached across
/// edits — because the underlying blocks/spans are already cached on the
/// container; the merge step is O(n) on the number of code regions.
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
        for region in sortedRanges {
            if region.location > location { return false }
            if location < region.location + region.length { return true }
        }
        return false
    }

    /// Whether `range` lies wholly inside one of the code regions.
    /// Empty ranges (length 0) at a region boundary are not considered
    /// inside; the spell checker never returns empty match ranges anyway.
    public func containsEntirely(_ range: NSRange) -> Bool {
        guard range.length > 0 else { return false }
        for region in sortedRanges {
            if region.location > range.location { return false }
            if region.location + region.length >= range.location + range.length {
                return true
            }
        }
        return false
    }
}

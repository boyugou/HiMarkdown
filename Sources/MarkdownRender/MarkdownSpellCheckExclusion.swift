import Foundation
import MarkdownCore
import PlatformKit

/// Computes source ranges within a parsed Markdown document where
/// spell-checking should be suppressed because the content is non-prose rather
/// than natural-language text.
///
/// The excluded ranges cover:
/// - Fenced code blocks (the entire block, including delimiters), also in quotes.
/// - Indented code blocks.
/// - Math blocks (the entire block, including delimiters).
/// - Front matter, HTML comments, raw HTML blocks, and reference definitions.
/// - Inline code spans and inline math spans (the entire span).
/// - Inline image spans (URL plus alt metadata).
/// - Inline HTML spans (`<kbd>`, `<samp>`, `<sub>`, `<sup>`, `<mark>`, `<ins>`,
///   `<u>`, and ruby): their tags and short symbolic content (shortcuts, sample
///   output) are not natural-language prose.
/// - Non-prose inline tokens: hashtags, wikilink targets/labels, emoji
///   shortcodes, and footnote references.
/// - Bare URLs and link destinations. The visible label of a bracketed link
///   remains ordinary prose.
///
/// Ranges are returned in document order as a disjoint cover so callers can
/// apply them directly to AppKit spell-check state after each render pass.
public enum MarkdownSpellCheckExclusion {
    /// Returns the source ranges where spell-checking should be
    /// suppressed for the given parsed document.
    public static func ranges(
        in document: ParsedMarkdown,
        restrictedTo: NSRange? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil,
        sourceOrderedBlockIndex: MarkdownSourceRangeIndex? = nil,
        sourceOrderedSpanIndex: MarkdownSourceRangeIndex? = nil
    ) -> [NSRange] {
        var result: [NSRange] = []
        let source = document.source as NSString
        let sourceLength = source.length

        let blocks = sourceOrderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        let blockIndices = restrictedTo.flatMap { sourceOrderedBlockIndex?.candidateIndices(touching: $0) }
            ?? blocks.indices
        for index in blockIndices {
            let block = blocks[index]
            if let restrictedTo {
                if block.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            }
            switch block.kind {
            case .fencedCodeBlock,
                 .fencedCodeDelimiter,
                 .indentedCodeBlock,
                 .mathBlock,
                 .mathBlockDelimiter,
                 .frontMatter,
                 .htmlComment,
                 .htmlBlock,
                 .referenceDefinition,
                 // Table rows are concealed under the rendered grid image; spell
                 // checking their hidden cell source wastes work and can leak a
                 // squiggle into the gap below the grid. Cells hold data/identifiers
                 // anyway, so exclude them like code.
                 .tableHeaderRow,
                 .tableSeparatorRow,
                 .tableDataRow:
                if let range = sanitized(block.sourceRange, sourceLength: sourceLength) {
                    result.append(range)
                }
            default:
                result.append(contentsOf: block.quotedCodeRanges.compactMap {
                    sanitized($0, sourceLength: sourceLength)
                })
            }
        }

        let spans = sourceOrderedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
        let spanIndices = restrictedTo.flatMap { sourceOrderedSpanIndex?.candidateIndices(touching: $0) }
            ?? spans.indices
        for index in spanIndices {
            let span = spans[index]
            if let restrictedTo {
                if span.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(span.sourceRange, restrictedTo) { continue }
            }
            switch span.kind {
            case .code, .inlineMath, .image,
                 .htmlInlineTag, .htmlUnderline, .ruby,
                 .hashtag, .wikilink, .emoji, .footnoteReference:
                if let range = sanitized(span.sourceRange, sourceLength: sourceLength) {
                    result.append(range)
                }
            case .link:
                guard let link = sanitized(span.sourceRange, sourceLength: sourceLength) else { continue }
                if source.character(at: link.location) == 0x5B {
                    // The hidden destination can still receive a red underline
                    // from AppKit. Never autocorrect a path or reference ID.
                    if let tail = sanitized(span.closingMarkupRange, sourceLength: sourceLength) {
                        result.append(tail)
                    }
                } else {
                    result.append(link)
                }
            default:
                break
            }
        }

        result.sort { $0.location < $1.location }
        return coalesced(result)
    }

    private static func sanitized(_ range: NSRange, sourceLength: Int) -> NSRange? {
        guard sourceLength > 0,
              range.location != NSNotFound,
              range.length > 0 else {
            return nil
        }

        let lower = max(0, range.location)
        guard lower < sourceLength else {
            return nil
        }

        let rawUpper = range.location > Int.max - range.length
            ? Int.max
            : range.location + range.length
        let upper = min(sourceLength, max(lower, rawUpper))
        guard upper > lower else {
            return nil
        }

        return NSRange(location: lower, length: upper - lower)
    }

    private static func coalesced(_ ranges: [NSRange]) -> [NSRange] {
        var merged: [NSRange] = []

        for range in ranges where range.location != NSNotFound && range.length > 0 {
            guard let last = merged.last else {
                merged.append(range)
                continue
            }

            let lastEnd = last.location + last.length
            let rangeEnd = range.location + range.length
            if range.location <= lastEnd {
                merged[merged.count - 1] = NSRange(
                    location: last.location,
                    length: max(lastEnd, rangeEnd) - last.location
                )
            } else {
                merged.append(range)
            }
        }

        return merged
    }
}

import Foundation

/// Counts how each parse resolved, so tests can prove that ordinary typing splices a slice
/// instead of silently re-parsing the whole document.
public struct ParseStatistics: Equatable, Sendable {
    /// Parses of the whole document (cold open, unsafe edit, or a guard that diverted a splice).
    public var fullParses = 0
    /// Parses of only the edit's slice, spliced into the previous parse.
    public var incrementalParses = 0
    /// Parses whose nested emphasis/link spans were rescanned over the whole document instead of spliced.
    public var nestedFullScans = 0

    public init() {}
}

/// A parsed document with every list derived from it that rendering and edit planning read.
/// The source-ordered variants are sorted by location; the plain ones are in parse order.
public struct MarkdownParseState: Sendable {
    public var document: ParsedMarkdown
    public var sourceOrderedBlocks: [MarkdownBlock]
    public var sourceOrderedSpans: [MarkdownSpan]
    public var nestedEmphasis: [MarkdownSpan]
    public var nestedLinks: [MarkdownSpan]
    public var sourceOrderedNestedEmphasis: [MarkdownSpan]
    public var sourceOrderedNestedLinks: [MarkdownSpan]
    public var linkedImages: [MarkdownParser.LinkedImage]
    public var sourceOrderedLinkedImages: [MarkdownParser.LinkedImage]
    /// Whether the text contains a `[![` badge opener. While false, an edit that adds none skips the badge pass.
    public var hasBadgeOpener: Bool

    public init(
        document: ParsedMarkdown,
        sourceOrderedBlocks: [MarkdownBlock],
        sourceOrderedSpans: [MarkdownSpan],
        nestedEmphasis: [MarkdownSpan],
        nestedLinks: [MarkdownSpan],
        sourceOrderedNestedEmphasis: [MarkdownSpan],
        sourceOrderedNestedLinks: [MarkdownSpan],
        linkedImages: [MarkdownParser.LinkedImage],
        sourceOrderedLinkedImages: [MarkdownParser.LinkedImage],
        hasBadgeOpener: Bool
    ) {
        self.document = document
        self.sourceOrderedBlocks = sourceOrderedBlocks
        self.sourceOrderedSpans = sourceOrderedSpans
        self.nestedEmphasis = nestedEmphasis
        self.nestedLinks = nestedLinks
        self.sourceOrderedNestedEmphasis = sourceOrderedNestedEmphasis
        self.sourceOrderedNestedLinks = sourceOrderedNestedLinks
        self.linkedImages = linkedImages
        self.sourceOrderedLinkedImages = sourceOrderedLinkedImages
        self.hasBadgeOpener = hasBadgeOpener
    }
}

/// What an incremental parse needs from the previous one.
public struct MarkdownParsePrior: Sendable {
    public var document: ParsedMarkdown
    public var nestedEmphasis: [MarkdownSpan]
    public var nestedLinks: [MarkdownSpan]
    /// Whether the previous text had a `[![` badge opener; true when that was never computed.
    public var hasBadgeOpener: Bool

    public init(
        document: ParsedMarkdown,
        nestedEmphasis: [MarkdownSpan],
        nestedLinks: [MarkdownSpan],
        hasBadgeOpener: Bool
    ) {
        self.document = document
        self.nestedEmphasis = nestedEmphasis
        self.nestedLinks = nestedLinks
        self.hasBadgeOpener = hasBadgeOpener
    }
}

extension MarkdownParseState {
    /// This state as the prior of the next incremental parse.
    public var asPrior: MarkdownParsePrior {
        MarkdownParsePrior(
            document: document,
            nestedEmphasis: nestedEmphasis,
            nestedLinks: nestedLinks,
            hasBadgeOpener: hasBadgeOpener
        )
    }
}

/// The reparsed slice of an incremental parse, in post-edit coordinates, and the text's net
/// length change. The slice can be wider than the window that was asked for. It is present only
/// when the block, span, and nested-span splices all held over it.
public struct MarkdownIncrementalWindow: Equatable, Sendable {
    public var safeRange: NSRange
    public var lengthDelta: Int

    public init(safeRange: NSRange, lengthDelta: Int) {
        self.safeRange = safeRange
        self.lengthDelta = lengthDelta
    }
}

public struct MarkdownParseResolution: Sendable {
    public var state: MarkdownParseState
    /// Set only when this parse spliced both the block/primary-span parse and the nested-span
    /// scans, so derived state can splice over the same slice rather than recompute over the
    /// whole document. Nil on a full parse.
    public var incrementalWindow: MarkdownIncrementalWindow?
    /// Set when the incremental splice could not hold and the parse or the nested-span scans were
    /// recomputed over the whole document. A span or construct can then have appeared or dissolved
    /// on lines far from the edit, so the render must restyle the whole document, not just the
    /// edit's window.
    public var recomputedWholesale: Bool
}

extension MarkdownParser {
    /// Parses `source`, reusing `prior` when the edit is local: only the slice `pendingRange`
    /// describes is re-parsed and spliced into the prior block list, which cuts the dominant
    /// per-keystroke parse cost from O(document) to roughly the affected paragraph. Falls back to
    /// a whole-document parse when there is no prior parse or pending window, or when
    /// `spliceAllowed` is false (the platform's guard for source-code mode, a magnified canvas,
    /// a forced full reparse, and changed syntax options, which invalidate everything).
    ///
    /// `prior` must describe the text the pending window is relative to: the last parse, with
    /// every edit since remapped into the coordinates of `source`.
    public func resolveParse(
        source: String,
        prior: MarkdownParsePrior?,
        pendingRange: NSRange?,
        spliceAllowed: Bool,
        statistics: inout ParseStatistics
    ) -> MarkdownParseResolution {
        let document: ParsedMarkdown
        let nestedEmphasis: [MarkdownSpan]
        let nestedLinks: [MarkdownSpan]
        var incrementalWindow: MarkdownIncrementalWindow?
        var recomputedWholesale = false
        if let prior, let pending = pendingRange, spliceAllowed {
            let priorDocument = prior.document
            let priorLength = (priorDocument.source as NSString).length
            let nsSource = source as NSString
            let newLength = nsSource.length
            // A slice that is (nearly) the whole document is re-parsed whole by design; the edit's
            // window still describes what changed. Any other fallback means the splice could not
            // hold, so the model may have changed on lines the window does not cover.
            let sliceIsSplittable = canSpliceIncrementally(
                priorLength: priorLength,
                newLength: newLength,
                safeRange: pending
            )
            var window = pending
            var splice = splicing(source: source, prior: priorDocument, safeRange: window)
            if splice == nil, sliceIsSplittable, let wider = MarkdownReparseWindowPlanner().selfContainedWindow(
                source: nsSource, sortedBlocks: priorDocument.blocks,
                editRange: NSRange(location: pending.location, length: pending.length - (newLength - priorLength)),
                editDelta: newLength - priorLength
            ), wider != pending {
                window = wider
                splice = splicing(source: source, prior: priorDocument, safeRange: window)
            }
            let incremental = splice ?? IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
            document = incremental.document
            if incremental.reparsedSliceBlocks == nil {
                statistics.fullParses += 1
                if sliceIsSplittable { recomputedWholesale = true }
            } else {
                statistics.incrementalParses += 1
            }
            // The nested-emphasis and nested-link scans splice the same way; they were the next
            // biggest per-keystroke cost after the block and span parses. Gate on the SAME
            // predicate `parseIncremental` used to decide whether it spliced: otherwise, when it
            // fell back to a whole-document parse, this would still splice prior nested spans with
            // the rejected position math and leave stale styling until the next full render.
            let safeStart = max(0, min(window.location, newLength))
            let safeEnd = max(safeStart, min(NSMaxRange(window), newLength))
            let safe = NSRange(location: safeStart, length: safeEnd - safeStart)
            if let sliceBlocks = incremental.reparsedSliceBlocks,
               Self.nestedSpliceIsSound(
                   priorSpans: prior.nestedEmphasis + prior.nestedLinks, safeRange: safe,
                   priorLength: priorLength, newLength: newLength
               ) {
                let slice = safe.length > 0 ? nsSource.substring(with: safe) : ""
                nestedEmphasis = nestedSpansIncremental(
                    scan: nestedEmphasisSpans,
                    slice: slice, sliceBlocks: sliceBlocks, safeRange: safe,
                    priorSpans: prior.nestedEmphasis, priorLength: priorLength, newLength: newLength
                )
                nestedLinks = nestedSpansIncremental(
                    scan: { slice, blocks in
                        nestedLinkSpans(slice, blocks: blocks, resolvingReferencesWith: incremental.documentDefinitions)
                    },
                    slice: slice, sliceBlocks: sliceBlocks, safeRange: safe,
                    priorSpans: prior.nestedLinks, priorLength: priorLength, newLength: newLength
                )
                // Both splices held over `safe`: the merged blocks, primary spans, and nested spans
                // all partition cleanly at its bounds, so derived state can splice over the same slice.
                incrementalWindow = MarkdownIncrementalWindow(safeRange: safe, lengthDelta: newLength - priorLength)
            } else {
                statistics.nestedFullScans += 1
                if incremental.reparsedSliceBlocks != nil { recomputedWholesale = true }
                nestedEmphasis = nestedEmphasisSpans(document.source, blocks: document.blocks)
                nestedLinks = nestedLinkSpans(document.source, blocks: document.blocks)
            }
        } else {
            statistics.fullParses += 1
            statistics.nestedFullScans += 1
            let blocks = parseBlocks(source)
            let inline = scanInlineContent(source, blocks: blocks, includeNested: true)
            document = ParsedMarkdown(source: source, blocks: blocks, spans: inline.primary)
            nestedEmphasis = inline.nestedEmphasis
            nestedLinks = inline.nestedLinks
        }

        let sourceOrderedNestedEmphasis = MarkdownReparseWindowPlanner.sourceOrderedSpans(nestedEmphasis)
        let sourceOrderedNestedLinks = MarkdownReparseWindowPlanner.sourceOrderedSpans(nestedLinks)
        // The badge pass (`[![alt](img)](href)`) has no incremental splice. A document without the
        // `[![` opener has no badges, and an edit whose lines add none cannot create one, so
        // ordinary typing skips even the opener search; a document that has one recomputes the pass
        // from the freshly parsed document.
        let linkedImages: [MarkdownParser.LinkedImage]
        let hasBadgeOpener: Bool
        if let incrementalWindow, prior?.hasBadgeOpener == false,
           !Self.containsLinkedImageOpener(
               in: document.source,
               range: NSRange(
                   location: max(0, incrementalWindow.safeRange.location - 2),
                   length: incrementalWindow.safeRange.length + 4
               )
           ) {
            // No opener before and none in or beside the edited lines: no badge can exist.
            linkedImages = []
            hasBadgeOpener = false
        } else {
            hasBadgeOpener = Self.containsLinkedImageOpener(in: document.source)
            linkedImages = hasBadgeOpener ? linkedImageSpans(document.source, blocks: document.blocks) : []
        }
        return MarkdownParseResolution(
            state: MarkdownParseState(
                document: document,
                sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks),
                sourceOrderedSpans: MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans),
                nestedEmphasis: nestedEmphasis,
                nestedLinks: nestedLinks,
                sourceOrderedNestedEmphasis: sourceOrderedNestedEmphasis,
                sourceOrderedNestedLinks: sourceOrderedNestedLinks,
                linkedImages: linkedImages,
                sourceOrderedLinkedImages: Self.sourceOrderedLinkedImages(linkedImages),
                hasBadgeOpener: hasBadgeOpener
            ),
            incrementalWindow: incrementalWindow,
            recomputedWholesale: recomputedWholesale
        )
    }
}

extension MarkdownParseState {
    /// The source ranges of spans that cross a soft line break (multi-line emphasis lives in the
    /// nested-emphasis spans; multi-line links and inline math in the primary span list), sorted
    /// by location. An incremental edit inside one would re-scan only the edited line's slice,
    /// missing the span's opener on the previous line, so edit recording widens such an edit to
    /// the whole document.
    public var multiLineSpanRanges: [NSRange] {
        Self.multiLineSpanRanges(spanGroups: [document.spans, nestedEmphasis, nestedLinks], source: document.source)
    }

    public static func multiLineSpanRanges(spanGroups: [[MarkdownSpan]], source: String) -> [NSRange] {
        let ns = source as NSString
        var multiLine: [NSRange] = []
        for group in spanGroups {
            for span in group {
                let range = span.sourceRange
                guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= ns.length else { continue }
                if ns.rangeOfCharacter(from: .newlines, range: range).location != NSNotFound {
                    multiLine.append(range)
                }
            }
        }
        multiLine.sort { $0.location < $1.location }
        return multiLine
    }
}

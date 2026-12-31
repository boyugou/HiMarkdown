import Foundation

extension MarkdownTextViewContainer {
    struct ParseResolution {
        let document: ParsedMarkdown
        let reparseBlocks: [MarkdownBlock]
        let sourceOrderedSpans: [MarkdownSpan]
        let blockIndex: MarkdownSourceRangeIndex
        let spanIndex: MarkdownSourceRangeIndex
        let nestedEmphasis: [MarkdownSpan]
        let nestedLinks: [MarkdownSpan]
        let sourceOrderedNestedEmphasis: [MarkdownSpan]
        let sourceOrderedNestedLinks: [MarkdownSpan]
        let linkedImages: [MarkdownParser.LinkedImage]
        let sourceOrderedLinkedImages: [MarkdownParser.LinkedImage]
        /// Set only when this edit spliced both the block/primary-span parse and
        /// the nested-span scans incrementally, so the derived-state refresh can
        /// splice its range lists over the same slice rather than recompute them
        /// over the whole document. `nil` on a full parse or a cache hit.
        var incrementalWindow: IncrementalDerivedWindow?
        /// Set when the incremental splice could not hold and the parse or the nested-span scans were
        /// recomputed over the whole document. A span or construct can then have appeared or
        /// dissolved on lines far from the edit, so the render must restyle the whole document, not
        /// just the edit's window.
        var recomputedWholesale = false
    }

    /// Returns the parsed document plus the nested-emphasis and nested-link
    /// span scans the renderer needs. Reuses the previous render's cached
    /// values on selection-only changes (cursor moves, focus toggles, etc.):
    /// the parse and the nested-span scans both depend only on the source text
    /// and the syntax options, both of which are part of the snapshot's
    /// equality contract, so when they match the previous snapshot the cached
    /// values are still exact. Skipping these turns a click in a long document
    /// from O(n) parse + O(n) two-pass nested-span scan (the dominant
    /// per-click cost) into an O(0) cache hit.
    func resolveParseAndNestedSpans(
        for snapshot: RenderSnapshot,
        previousSnapshot: RenderSnapshot?
    ) -> ParseResolution {
        if let cachedDocument = lastRenderedDocument,
           let cachedBlocks = lastRenderedReparseBlocks,
           let cachedSourceOrderedSpans = lastRenderedSourceOrderedSpans,
           let cachedBlockIndex = lastRenderedBlockIndex,
           let cachedSpanIndex = lastRenderedSpanIndex,
           let cachedEmphasis = lastRenderedNestedEmphasisSpans,
           let cachedLinks = lastRenderedNestedLinkSpans,
           let cachedSourceOrderedEmphasis = lastRenderedSourceOrderedNestedEmphasisSpans,
           let cachedSourceOrderedLinks = lastRenderedSourceOrderedNestedLinkSpans,
           let cachedLinkedImages = lastRenderedLinkedImages,
           let cachedSourceOrderedLinkedImages = lastRenderedSourceOrderedLinkedImages,
           let previousSnapshot,
           lastRenderedTextVersion == textVersion,
           coversDisplayMathConstructsMemoized(cachedDocument, text: snapshot.text),
           previousSnapshot.syntaxOptions == snapshot.syntaxOptions,
           pendingReparseRange == nil,
           !isCanvasMagnified,
           !pendingForceFullReparse {
            return ParseResolution(
                document: cachedDocument,
                reparseBlocks: cachedBlocks,
                sourceOrderedSpans: cachedSourceOrderedSpans,
                blockIndex: cachedBlockIndex,
                spanIndex: cachedSpanIndex,
                nestedEmphasis: cachedEmphasis,
                nestedLinks: cachedLinks,
                sourceOrderedNestedEmphasis: cachedSourceOrderedEmphasis,
                sourceOrderedNestedLinks: cachedSourceOrderedLinks,
                linkedImages: cachedLinkedImages,
                sourceOrderedLinkedImages: cachedSourceOrderedLinkedImages,
                incrementalWindow: nil
            )
        }

        // Incremental parse fast path: when a text edit happened with a safe reparse range and
        // there is a prior parse, only the affected slice is re-parsed and spliced in. It falls
        // back to a whole-document parse when the prior parse is missing, when the safe range
        // covers (almost) the whole document, or when the syntax options changed.
        let resolved = resolveCurrentSourceParse(previousOptions: previousSnapshot?.syntaxOptions)
        lastRenderedHasBadgeOpener = resolved.state.hasBadgeOpener
        // The parse can take in more lines than the edit asked for, and they are styled with it.
        if let slice = resolved.incrementalWindow?.safeRange {
            pendingReparseRange = pendingReparseRange.map { NSUnionRange($0, slice) }
        }
        let state = resolved.state
        return ParseResolution(
            document: state.document,
            reparseBlocks: state.sourceOrderedBlocks,
            sourceOrderedSpans: state.sourceOrderedSpans,
            blockIndex: MarkdownSourceRangeIndex(sourceOrderedRanges: state.sourceOrderedBlocks.map(\.sourceRange)),
            spanIndex: MarkdownSourceRangeIndex(sourceOrderedRanges: state.sourceOrderedSpans.map(\.sourceRange)),
            nestedEmphasis: state.nestedEmphasis,
            nestedLinks: state.nestedLinks,
            sourceOrderedNestedEmphasis: state.sourceOrderedNestedEmphasis,
            sourceOrderedNestedLinks: state.sourceOrderedNestedLinks,
            linkedImages: state.linkedImages,
            sourceOrderedLinkedImages: state.sourceOrderedLinkedImages,
            incrementalWindow: resolved.incrementalWindow.map {
                IncrementalDerivedWindow(safeRange: $0.safeRange, lengthDelta: $0.lengthDelta)
            },
            // A forced parse means the edit's window does not cover all that can change.
            recomputedWholesale: resolved.recomputedWholesale || pendingForceFullReparse
        )
    }

    private var priorRender: MarkdownParsePrior? {
        guard let document = lastRenderedDocument, let emphasis = lastRenderedNestedEmphasisSpans,
              let links = lastRenderedNestedLinkSpans else { return nil }
        return MarkdownParsePrior(
            document: document, nestedEmphasis: emphasis, nestedLinks: links,
            hasBadgeOpener: lastRenderedHasBadgeOpener ?? true
        )
    }

    var parseBeforeEdit: MarkdownParsePrior {
        if lastRenderedTextVersion == textVersion, lastRenderedSnapshot?.syntaxOptions == syntaxOptions,
           let priorRender { return priorRender }
        return resolveCurrentSourceParse(previousOptions: lastRenderedSnapshot?.syntaxOptions).state.asPrior
    }

    func resolveCurrentSourceParse(previousOptions: MarkdownSyntaxOptions?) -> MarkdownParseResolution {
        let parser = MarkdownParser(syntaxOptions: syntaxOptions)
        let spliceAllowed = previousOptions == syntaxOptions
            && !sourceCodeMode
            && !isCanvasMagnified
            && !pendingForceFullReparse
        return parser.resolveParse(
            source: textView.string,
            prior: priorRender,
            pendingRange: pendingReparseRange,
            spliceAllowed: spliceAllowed,
            statistics: &parseStatistics
        )
    }
}

extension MarkdownTextViewContainer {
    /// `coversDisplayMathConstructs` falls back to a whole-source `$$` scan,
    /// which ran on EVERY cursor move in a large document (the dominant
    /// per-arrow-key cost, ~40 ms at 10 MB). The answer only depends on the
    /// text, so it is memoized by `textVersion`: cursor movement between
    /// edits answers in O(1), and each edit pays at most one scan on its
    /// first subsequent selection change. The math-block flag short-circuit
    /// keeps math-bearing documents at O(1) outright.
    private func coversDisplayMathConstructsMemoized(_ document: ParsedMarkdown, text: String) -> Bool {
        if lastRenderedContainsMathBlock { return true }
        if coversDisplayMathMemoVersion == textVersion { return coversDisplayMathMemoResult }
        let result = document.coversDisplayMathConstructs(in: text)
        coversDisplayMathMemoVersion = textVersion
        coversDisplayMathMemoResult = result
        return result
    }
}

private extension ParsedMarkdown {
    func coversDisplayMathConstructs(in source: String) -> Bool {
        if blocks.contains(where: { $0.kind == .mathBlock }) {
            return true
        }

        let nsSource = source as NSString
        guard nsSource.range(of: "$$").location != NSNotFound else {
            return true
        }
        return !sourceContainsDisplayMathDelimiterLine(source)
    }

    func sourceContainsDisplayMathDelimiterLine(_ source: String) -> Bool {
        source.split(separator: "\n", omittingEmptySubsequences: false).contains { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("$$")
        }
    }
}

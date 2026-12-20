import Foundation

extension MarkdownTextViewContainer {
    /// The reparsed slice of an incremental edit, in post-edit coordinates,
    /// plus the edit's net length change. Supplied to
    /// `refreshLastRenderedDerivedState` so it can splice the last render's
    /// derived range lists instead of recomputing them over the whole document.
    struct IncrementalDerivedWindow {
        let safeRange: NSRange
        let lengthDelta: Int
    }

    /// Splices the last render's derived state after an incremental edit whose
    /// reparsed slice is `window` (post-edit coordinates) with net length change
    /// `lengthDelta`. Returns true and installs the new derived state on
    /// success; returns false (the caller then recomputes every pass in full)
    /// when a prior list is missing or a range straddles a slice boundary.
    ///
    /// The caller only supplies a window when the parser's block / primary-span
    /// splice AND the nested-span splice both held for this edit, which
    /// guarantees the merged source-ordered blocks, primary spans, and nested
    /// spans all partition cleanly at `window`'s boundaries — nothing straddles.
    /// The slice is therefore exactly the elements whose location lies inside
    /// the window; prefix elements carry over verbatim and suffix elements shift
    /// by `lengthDelta`, mirroring `MarkdownParser.parseIncrementalWithSliceBlocks`.
    func spliceLastRenderedDerivedState(
        document: ParsedMarkdown,
        sourceOrderedBlocks: [MarkdownBlock],
        sourceOrderedSpans: [MarkdownSpan],
        window: NSRange,
        lengthDelta: Int
    ) -> Bool {
        guard let priorMath = lastRenderedMathBlockRanges,
              let priorFenced = lastRenderedFencedCodeBlockRanges,
              let priorTable = lastRenderedTableBlockRanges,
              let priorExclusion = lastRenderedCodeExclusionRanges,
              let priorMathRegion = lastRenderedMathRegionRanges else {
            return false
        }
        let priorMultiLine = lastRenderedMultiLineSpanRanges

        // Slice the merged lists. A nil result means a boundary element extends
        // into the slice, violating the clean-partition precondition, so a full
        // recompute is the safe answer.
        guard let sliceBlocks = MarkdownDerivedRangeSplice.windowSlice(
                  sourceOrderedBlocks,
                  window: window,
                  range: { $0.sourceRange }
              ),
              let sliceSpans = MarkdownDerivedRangeSplice.windowSlice(
                  sourceOrderedSpans,
                  window: window,
                  range: { $0.sourceRange }
              ),
              let sliceNestedEmphasis = MarkdownDerivedRangeSplice.windowSlice(
                  lastRenderedSourceOrderedNestedEmphasisSpans ?? [], window: window, range: { $0.sourceRange }
              ),
              let sliceNestedLinks = MarkdownDerivedRangeSplice.windowSlice(
                  lastRenderedSourceOrderedNestedLinkSpans ?? [], window: window, range: { $0.sourceRange }
              ) else {
            return false
        }

        func spliceRanges(prior: [NSRange], windowRanges: [NSRange], coalesce: Bool) -> [NSRange]? {
            MarkdownDerivedRangeSplice.splice(
                prior: prior, windowRanges: windowRanges,
                window: window, lengthDelta: lengthDelta, coalesce: coalesce
            )
        }

        // Pass 1: math / fenced / editable-table block ranges.
        let (windowMath, windowFenced, windowTable) = mathFencedTableRanges(in: sliceBlocks)
        guard let math = spliceRanges(prior: priorMath, windowRanges: windowMath, coalesce: false),
              let fenced = spliceRanges(prior: priorFenced, windowRanges: windowFenced, coalesce: false),
              let table = spliceRanges(prior: priorTable, windowRanges: windowTable, coalesce: false) else {
            return false
        }

        // Pass 2: spell-check code-exclusion cover (coalesced across seams).
        let windowExclusion = MarkdownSpellCheckExclusion.ranges(
            in: document, sourceOrderedBlocks: sliceBlocks, sourceOrderedSpans: sliceSpans
        )
        guard let exclusion = spliceRanges(prior: priorExclusion, windowRanges: windowExclusion, coalesce: true) else {
            return false
        }

        // Pass 3: math hit-test regions (math blocks/delimiters + inline math).
        let windowMathRegion = MarkdownMathRangeIndex.regionRanges(blocks: sliceBlocks, spans: sliceSpans)
        guard let mathRegion = spliceRanges(prior: priorMathRegion, windowRanges: windowMathRegion, coalesce: false)
        else {
            return false
        }

        // Pass 4: spans crossing a soft line break.
        let windowMultiLine = multiLineSpanRanges(
            spanGroups: [sliceSpans, sliceNestedEmphasis, sliceNestedLinks],
            source: document.source
        )
        guard let multiLine = spliceRanges(prior: priorMultiLine, windowRanges: windowMultiLine, coalesce: false) else {
            return false
        }

        lastRenderedMathBlockRanges = math
        lastRenderedFencedCodeBlockRanges = fenced
        lastRenderedTableBlockRanges = table
        lastRenderedContainsMathBlock = !math.isEmpty
        lastRenderedContainsFencedCodeBlock = !fenced.isEmpty
        lastRenderedCodeExclusionRanges = exclusion
        spellCheckLayoutDelegate.exclusionIndex = MarkdownCodeRangeIndex(sortedRanges: exclusion)
        lastRenderedMathRegionRanges = mathRegion
        lastRenderedMathRangeIndex = MarkdownMathRangeIndex(sortedRanges: mathRegion)
        lastRenderedMultiLineSpanRanges = multiLine
        return true
    }
}

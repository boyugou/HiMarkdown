import Foundation

extension MarkdownTextViewContainer {
    /// Drops every cached artifact of the previous render — the parsed
    /// document, its block/span caches, and the render snapshot — so neither
    /// the reparse-window planner nor the incremental splice can consume a
    /// parse describing content the editor no longer displays. Used when the
    /// text is replaced wholesale (tab switch, file load, revert): the next
    /// edit then takes the full-reparse path and the next render performs a
    /// full parse.
    func clearLastRenderedParseState() {
        lastRenderedDocument = nil // didSet clears the derived range indexes
        lastRenderedReparseBlocks = nil
        lastRenderedSnapshot = nil
        lastRenderedSourceOrderedSpans = nil
        lastRenderedNestedEmphasisSpans = nil
        lastRenderedNestedLinkSpans = nil
        lastRenderedSourceOrderedNestedEmphasisSpans = nil
        lastRenderedSourceOrderedNestedLinkSpans = nil
        lastRenderedLinkedImages = nil
        lastRenderedSourceOrderedLinkedImages = nil
        lastRenderedHasBadgeOpener = nil
    }

    /// Recomputes the derived state four render passes maintain: the
    /// math/fenced/table block-range scan, the spell-check code-exclusion index,
    /// the math hit-test index, and the multi-line-span scan. When
    /// `incrementalWindow` is supplied and the last render's derived state can be
    /// spliced against it, only the reparsed slice is rescanned and the rest is
    /// carried over; otherwise every pass recomputes over the whole document.
    func refreshLastRenderedDerivedState(
        document: ParsedMarkdown?,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil,
        incrementalWindow: IncrementalDerivedWindow? = nil
    ) {
        guard let document else {
            lastRenderedContainsMathBlock = false
            lastRenderedContainsFencedCodeBlock = false
            lastRenderedTableBlockRanges = nil
            lastRenderedFencedCodeBlockRanges = nil
            lastRenderedMathBlockRanges = nil
            lastRenderedCodeExclusionRanges = nil
            lastRenderedMathRegionRanges = nil
            spellCheckLayoutDelegate.exclusionIndex = nil
            lastRenderedMathRangeIndex = nil
            lastRenderedMultiLineSpanRanges = []
            return
        }

        if let incrementalWindow,
           let sourceOrderedBlocks,
           let sourceOrderedSpans,
           spliceLastRenderedDerivedState(
               document: document,
               sourceOrderedBlocks: sourceOrderedBlocks,
               sourceOrderedSpans: sourceOrderedSpans,
               window: incrementalWindow.safeRange,
               lengthDelta: incrementalWindow.lengthDelta
           ) {
            derivedStateSpliceCount += 1
            return
        }

        let blocks = sourceOrderedBlocks ?? document.blocks
        let (mathRanges, fencedRanges, tableRanges) = mathFencedTableRanges(in: blocks)
        lastRenderedMathBlockRanges = mathRanges
        lastRenderedFencedCodeBlockRanges = fencedRanges
        lastRenderedTableBlockRanges = tableRanges
        lastRenderedContainsMathBlock = !mathRanges.isEmpty
        lastRenderedContainsFencedCodeBlock = !fencedRanges.isEmpty

        let exclusionRanges = MarkdownSpellCheckExclusion.ranges(
            in: document,
            sourceOrderedBlocks: sourceOrderedBlocks,
            sourceOrderedSpans: sourceOrderedSpans
        )
        lastRenderedCodeExclusionRanges = exclusionRanges
        spellCheckLayoutDelegate.exclusionIndex = MarkdownCodeRangeIndex(sortedRanges: exclusionRanges)

        let mathRegionRanges = MarkdownMathRangeIndex.regionRanges(
            blocks: sourceOrderedBlocks ?? document.blocks,
            spans: sourceOrderedSpans ?? document.spans
        )
        lastRenderedMathRegionRanges = mathRegionRanges
        lastRenderedMathRangeIndex = MarkdownMathRangeIndex(sortedRanges: mathRegionRanges)

        lastRenderedMultiLineSpanRanges = multiLineSpanRanges(
            spanGroups: [
                document.spans,
                lastRenderedNestedEmphasisSpans ?? [],
                lastRenderedNestedLinkSpans ?? []
            ],
            source: document.source
        )
    }

    /// The math-block / fenced-code / editable-table source ranges in `blocks`
    /// (assumed source-ordered). Shared by the full recompute and, over the
    /// reparsed slice, the incremental splice. Table rows are grouped into their
    /// whole-table range via `editableTableRange`.
    func mathFencedTableRanges(
        in blocks: [MarkdownBlock]
    ) -> (math: [NSRange], fenced: [NSRange], table: [NSRange]) {
        var mathRanges: [NSRange] = []
        var fencedRanges: [NSRange] = []
        var tableRanges: [NSRange] = []
        var index = blocks.startIndex
        while index < blocks.endIndex {
            let block = blocks[index]
            switch block.kind {
            case .mathBlock:
                mathRanges.append(block.sourceRange)
                index += 1
            case .fencedCodeBlock:
                fencedRanges.append(block.sourceRange)
                index += 1
            case .tableHeaderRow, .tableSeparatorRow:
                // A headed table anchors on its header row; a headerless one on
                // its separator row (the separator of a headed table is consumed
                // by the header case above, so a `.tableSeparatorRow` reaching
                // here is genuinely headerless). Both are frozen, in-place-editable
                // tables the Table menu/toolbar should activate over.
                if let tableRange = editableTableRange(startingAt: index, in: blocks) {
                    tableRanges.append(tableRange.range)
                    index = tableRange.endIndex
                } else {
                    index += 1
                }
            default:
                index += 1
            }
        }
        return (mathRanges, fencedRanges, tableRanges)
    }

    /// The source ranges of spans in `spanGroups` that cross a soft line break; see
    /// `MarkdownParseState.multiLineSpanRanges`.
    func multiLineSpanRanges(spanGroups: [[MarkdownSpan]], source: String) -> [NSRange] {
        MarkdownParseState.multiLineSpanRanges(spanGroups: spanGroups, source: source)
    }

    private func editableTableRange(
        startingAt index: [MarkdownBlock].Index,
        in blocks: [MarkdownBlock]
    ) -> (range: NSRange, endIndex: [MarkdownBlock].Index)? {
        guard index + 1 < blocks.endIndex,
              tableRowsAreAdjacent(blocks[index], blocks[index + 1]) else {
            return nil
        }
        // Two accepted openings: a header immediately followed by a separator
        // (headed), or a separator immediately followed by a data row (headerless).
        let headed = blocks[index].kind == .tableHeaderRow && blocks[index + 1].kind == .tableSeparatorRow
        let headerless = blocks[index].kind == .tableSeparatorRow && blocks[index + 1].kind == .tableDataRow
        guard headed || headerless else { return nil }

        let startLocation = blocks[index].sourceRange.location
        var endLocation = NSMaxRange(blocks[index + 1].sourceRange)
        var cursor = index + 2
        while cursor < blocks.endIndex,
              blocks[cursor].kind == .tableDataRow,
              tableRowsAreAdjacent(blocks[cursor - 1], blocks[cursor]) {
            endLocation = NSMaxRange(blocks[cursor].sourceRange)
            cursor += 1
        }

        return (
            NSRange(location: startLocation, length: endLocation - startLocation),
            cursor
        )
    }

    private func tableRowsAreAdjacent(_ lhs: MarkdownBlock, _ rhs: MarkdownBlock) -> Bool {
        NSMaxRange(lhs.sourceRange) <= rhs.sourceRange.location
            && rhs.sourceRange.location - NSMaxRange(lhs.sourceRange) <= 2
    }
}

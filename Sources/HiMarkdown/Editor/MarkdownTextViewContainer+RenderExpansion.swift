import Foundation

extension MarkdownTextViewContainer {
    func activeRangeExpansion(
        previousSnapshot: RenderSnapshot,
        snapshot: RenderSnapshot,
        pendingRange: NSRange?,
        fullRange: NSRange,
        source: NSString,
        document: ParsedMarkdown? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil
    ) -> NSRange? {
        let previousRanges = previousSnapshot.activeRanges
        let currentRanges = snapshot.activeRanges
        let rangesToExpand: [NSRange]

        if let pendingRange, previousRanges == currentRanges {
            rangesToExpand = currentRanges.filter {
                $0.clamped(to: fullRange).intersectsOrTouches(pendingRange)
            }
        } else {
            rangesToExpand = previousRanges + currentRanges
        }

        var expansion: NSRange?
        for activeRange in rangesToExpand {
            let clampedActiveRange = activeRange.clamped(to: fullRange)
            let renderRange = renderExpansionRange(
                for: clampedActiveRange,
                source: source,
                fullRange: fullRange,
                document: document,
                sourceOrderedBlocks: sourceOrderedBlocks
            )
            expansion = expansion.map { NSUnionRange($0, renderRange) } ?? renderRange
        }

        return expansion
    }

    func renderExpansionRange(
        for activeRange: NSRange,
        source: NSString,
        fullRange: NSRange,
        document: ParsedMarkdown? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil
    ) -> NSRange {
        // The WHOLE selection, not just its start: the visibility policy
        // reveals markup in every span/block the selection intersects, so a
        // multi-paragraph drag must widen the partial render to all of its
        // paragraphs or the later ones reveal only on a full render. A huge
        // selection naturally degrades to (nearly) the full document, which
        // the apply path already treats as a full render.
        let probeRange = activeRange.length == 0
            ? activeRange.zeroLengthProbeRange
            : activeRange.clamped(to: fullRange)
        let paragraphRange = source.paragraphRange(for: probeRange)
        var expansion = paragraphRange
        let blocks = expansionBlocks(document: document, sourceOrderedBlocks: sourceOrderedBlocks)

        // One pass over the source-ordered blocks up to the probe: a block that
        // reveals as a WHOLE on caret entry — display math, a fenced code block
        // (which includes Mermaid) — widens the render to its full source range.
        // Alert callouts stay rendered; their marker reveals on just its own line.
        if let blocks {
            for block in blocks {
                if block.sourceRange.location > probeRange.upperBound { break }
                guard block.sourceRange.intersectsOrTouches(probeRange) else { continue }
                switch block.kind {
                case .mathBlock, .fencedCodeBlock:
                    expansion = NSUnionRange(expansion, block.sourceRange.clamped(to: fullRange))
                default:
                    break
                }
            }
        }

        // An exact range can partially cover a table at either endpoint. Any
        // table between those endpoints is already inside the paragraph window.
        let tableProbes = probeRange.length > 1
            ? [
                NSRange(location: probeRange.location, length: 1),
                NSRange(location: probeRange.upperBound - 1, length: 1)
            ]
            : [probeRange]
        for probe in tableProbes {
            if let tableRange = renderedTableRange(
                containing: probe,
                document: document,
                sourceOrderedBlocks: sourceOrderedBlocks
            ) {
                expansion = NSUnionRange(expansion, tableRange.clamped(to: fullRange))
            }
            if let blocks, let quotedTable = renderer.quotedTableRange(
                containing: probe,
                orderedBlocks: blocks,
                source: source
            ) {
                expansion = NSUnionRange(expansion, quotedTable.clamped(to: fullRange))
            }
        }

        // An inline span that crosses a soft line break (multi-line emphasis
        // or link) reveals as a WHOLE, but the paragraph expansion above
        // covers only the probed line: entering from one line half-revealed
        // the span, and leaving from the other line left the far delimiter
        // revealed indefinitely (selection-only cache hits never heal it).
        for spanRange in lastRenderedMultiLineSpanRanges where spanRange.intersectsOrTouches(probeRange) {
            expansion = NSUnionRange(expansion, spanRange.clamped(to: fullRange))
        }

        // Whole lines: a block's range stops before its last line's terminator, but the
        // terminator can carry the block's attributes (the active display-math preview
        // reserves its gap on the newline after the closing fence), so the apply window
        // must include it.
        return source.paragraphRange(for: expansion.clamped(to: fullRange))
    }

    func renderedTableRange(
        containing range: NSRange,
        document: ParsedMarkdown? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil
    ) -> NSRange? {
        guard let blocks = expansionBlocks(document: document, sourceOrderedBlocks: sourceOrderedBlocks)
        else { return nil }
        var currentRun: NSRange?
        var currentRunContainsProbe = false

        for block in blocks where block.kind.isRenderedTableRow {
            if let run = currentRun,
               block.sourceRange.isLineAdjacent(to: run) || block.sourceRange.intersectsOrTouches(run) {
                currentRun = NSUnionRange(run, block.sourceRange)
            } else {
                if currentRunContainsProbe {
                    return currentRun
                }
                if block.sourceRange.location > range.upperBound + 2 {
                    break
                }
                currentRun = block.sourceRange
                currentRunContainsProbe = false
            }

            if block.sourceRange.intersectsOrTouches(range) {
                currentRunContainsProbe = true
            }
        }
        return currentRunContainsProbe ? currentRun : nil
    }

    private func expansionBlocks(
        document: ParsedMarkdown?,
        sourceOrderedBlocks: [MarkdownBlock]?
    ) -> [MarkdownBlock]? {
        if let sourceOrderedBlocks {
            return sourceOrderedBlocks
        }
        if let document {
            return MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        }
        if let lastRenderedReparseBlocks {
            return lastRenderedReparseBlocks
        }
        return lastRenderedDocument.map { MarkdownReparseWindowPlanner.sourceOrderedBlocks($0.blocks) }
    }
}

private extension NSRange {
    var upperBound: Int {
        location + length
    }

    var zeroLengthProbeRange: NSRange {
        NSRange(location: location, length: 0)
    }

    func intersectsOrTouches(_ other: NSRange) -> Bool {
        location <= other.upperBound && other.location <= upperBound
    }

    func isLineAdjacent(to other: NSRange) -> Bool {
        let gap = if upperBound <= other.location {
            other.location - upperBound
        } else {
            location - other.upperBound
        }
        return (0...2).contains(gap)
    }
}

private extension MarkdownBlock.Kind {
    var isRenderedTableRow: Bool {
        switch self {
        case .tableHeaderRow, .tableSeparatorRow, .tableDataRow:
            true
        default:
            false
        }
    }
}

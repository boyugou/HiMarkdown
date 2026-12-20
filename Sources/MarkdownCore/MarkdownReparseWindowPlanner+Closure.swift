import Foundation

extension MarkdownReparseWindowPlanner {
    /// Grows `window` until it is closed under every rule that widens a reparse
    /// window: a boundary-sensitive block the window touches is taken whole, a
    /// touched table is taken whole, a paragraph or quote run carrying an
    /// emphasis delimiter is taken whole, and an indented line travels with the
    /// line that decides its kind.
    ///
    /// Each rule can land an edge inside a block another rule keeps whole (the
    /// indented-line rule steps one line up, which can be the last line of a
    /// multi-line comment), so the rules run to a fixed point rather than once
    /// each in sequence. Returns nil when the closure needs the whole document.
    func closedWindow(
        _ window: NSRange,
        source: String,
        sortedBlocks: [MarkdownBlock],
        mapped: (NSRange) -> NSRange,
        expandingEmphasisRuns: Bool,
        blockIndex: MarkdownSourceRangeIndex? = nil
    ) -> NSRange? {
        let nsSource = source as NSString
        var window = window
        var passes = 0
        var grew = true
        while grew {
            grew = false
            // Termination backstop: growth is monotone over valid ranges, but a
            // mapped pre-edit block can go degenerate around a deletion; a window
            // that has not settled quickly is effectively document-scale anyway.
            passes += 1
            if passes > 32 { return nil }

            let touched = touchedBlocks(intersecting: window, in: sortedBlocks, blockIndex: blockIndex)
            for block in touched where block.kind.requiresBlockBoundaryReparse {
                let expanded = NSUnionRange(window, mapped(block.sourceRange))
                if expanded != window { window = expanded; grew = true }
            }
            if touched.contains(where: { $0.kind.isTableRowKind }) {
                let expanded = NSUnionRange(window, mapped(tableRange(containing: window, in: sortedBlocks)))
                if expanded != window { window = expanded; grew = true }
            }

            // Emphasis-family delimiters (* _ $) pair across soft breaks WITHIN a
            // run of consecutive same-kind blocks (the multi-line emphasis pass's
            // exact grouping), so a slice that re-scans only part of a run
            // re-pairs against partial context. A run carrying such a delimiter
            // is covered whole (capped at 64 blocks; beyond that, full).
            if expandingEmphasisRuns {
                switch emphasisRunExpansion(
                    source: source,
                    plannedRange: window,
                    sortedBlocks: sortedBlocks,
                    mapped: mapped
                ) {
                case .none: break
                case .expand(let runWindow):
                    let expanded = NSUnionRange(window, runWindow)
                    if expanded != window { window = expanded; grew = true }
                case .full: return nil
                }
            }

            let indentClosed = closedOverIndentedDependents(window, in: nsSource)
            if indentClosed != window { window = indentClosed; grew = true }

            let htmlClosed = closedOverHTMLBlockTail(window, in: nsSource)
            if htmlClosed != window { window = htmlClosed; grew = true }

            // Whole lines only. A block range stops before its terminator, so a
            // window unioned with one ends on that newline; the guards that run
            // on the final window scan the line "below" it and must not mistake
            // the window's own last line for it.
            if window.location >= 0, NSMaxRange(window) <= nsSource.length {
                let aligned = nsSource.paragraphRange(for: window)
                if aligned != window { window = aligned; grew = true }
            }

            // Re-guard only against PARTIAL swallowing: a window that fully
            // contains a fence/math block is the designed fast path; one whose
            // edge cuts through it would close the fence at the window edge and
            // leave everything below stale.
            if grew, windowPartiallySwallowsStructuralDelimiter(window, in: sortedBlocks, mapped: mapped) {
                return nil
            }
        }
        return window
    }
}

extension MarkdownReparseWindowPlanner {
    /// The checks that react to the blockhood of the lines just outside
    /// `window`: a `:`-shaped line below pairs with the window's last line as a
    /// definition term, and an underline-shaped line fuses with the text above
    /// it into a setext heading. Either relationship changes when the window's
    /// edge line changes kind, and the window cannot see its partner.
    func neighborShapesRequireFullReparse(
        source: String,
        window: NSRange,
        sortedBlocks: [MarkdownBlock],
        mapped: (NSRange) -> NSRange
    ) -> Bool {
        if editNeighborsDefinitionShape(source: source, touchedRange: window) { return true }
        return setextFormationRequiresFullReparse(
            source: source,
            touchedRange: window,
            headingRanges: sortedBlocks.compactMap { block in
                if case .heading = block.kind { mapped(block.sourceRange) } else { nil }
            }
        )
    }
}

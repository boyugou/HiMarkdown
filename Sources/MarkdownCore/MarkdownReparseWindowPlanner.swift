import Foundation

public struct MarkdownReparseWindowPlanner {
    public init() {}

    /// - Parameter editDelta: the net character-count change the edit applied
    ///   (new length − prior length). Used to map prior (pre-edit) block ranges
    ///   into the new source when widening to a boundary-sensitive block the edit
    ///   grew or shrank. Defaults to 0 for callers probing a window without an
    ///   actual edit (the block model already matches `source`).
    /// - Parameter sourceOrderedBlockIndex: An index over the source-ordered
    ///   prior blocks, in the same pre-edit coordinates as `parsedBlocks`.
    public func reparseRange(
        source: String,
        parsedBlocks: [MarkdownBlock],
        editRange: NSRange,
        editDelta: Int = 0,
        parsedBlocksAreSourceOrdered: Bool = false,
        sourceOrderedBlockIndex: MarkdownSourceRangeIndex? = nil
    ) -> NSRange {
        let nsSource = source as NSString
        let sourceLength = nsSource.length
        let fullDocumentRange = NSRange(location: 0, length: sourceLength)
        // The edited text as it is now: a deletion at the end leaves `editRange` past the end.
        let editedNow = NSRange(location: editRange.location, length: editRange.length + editDelta)
        guard editRange.length >= 0,
              MarkdownSelectionRangeValidator.isValid(editedNow, sourceLength: sourceLength) else {
            return fullDocumentRange
        }
        let sortedBlocks = parsedBlocksAreSourceOrdered ? parsedBlocks : Self.sourceOrderedBlocks(parsedBlocks)

        let selfContained = selfContainedWindow(
            source: nsSource,
            sortedBlocks: sortedBlocks,
            editRange: editRange,
            editDelta: editDelta,
            blockIndex: sourceOrderedBlockIndex
        )
        if let selfContained, selfContained.length <= Self.promptWindowLength { return selfContained }
        let window = windowInsideRun(
            source: source,
            sortedBlocks: sortedBlocks,
            editRange: editRange,
            editDelta: editDelta,
            sourceOrderedBlockIndex: sourceOrderedBlockIndex
        )
        return window == fullDocumentRange ? selfContained ?? window : window
    }

    /// A window inside a long run of lines without a blank line, such as a list of hundreds of
    /// items. What an edit can change beyond its own line differs for each kind of block, so every
    /// case that these rules do not know to be local takes the whole document.
    private func windowInsideRun(
        source: String,
        sortedBlocks: [MarkdownBlock],
        editRange: NSRange,
        editDelta: Int,
        sourceOrderedBlockIndex: MarkdownSourceRangeIndex?
    ) -> NSRange {
        let nsSource = source as NSString
        let sourceLength = nsSource.length
        let fullDocumentRange = NSRange(location: 0, length: sourceLength)

        // Direct line-range queries, NOT a SourceLineIndex build: constructing
        // the index copies and scans the whole document, and this runs on
        // every keystroke.
        guard var plannedRange = SourceLineIndex.affectedFullLineRange(
            for: editRange,
            in: nsSource
        ) else {
            return fullDocumentRange
        }
        // `editRange` is in pre-edit coordinates, so the lines above are those the edit's START
        // touches. A line break inside the inserted text splits a line, and the line that now
        // starts at the end of the inserted text (the old line's tail) changed with it: take
        // the lines around the end of the inserted text too.
        let insertedEnd = min(editRange.location + max(0, editRange.length + editDelta), sourceLength)
        if let endWindow = SourceLineIndex.affectedFullLineRange(
            for: NSRange(location: insertedEnd, length: 0),
            in: nsSource
        ) {
            plannedRange = NSUnionRange(plannedRange, endWindow)
        }

        // Prior block ranges are in PRE-edit coordinates. Widening the window to a
        // boundary-sensitive block uses those ranges, but the edit shifted every
        // position at or beyond its end by `editDelta`. For the block the edit grew
        // (e.g. typing inside a fenced code block moves its closing fence down),
        // the pre-edit upper bound trails the new source, so an un-mapped union
        // would stop the slice before the block's new end and re-parse it as an
        // unterminated block. Map each prior range to new coordinates first.
        func mappedToNewCoordinates(_ range: NSRange) -> NSRange {
            guard editDelta != 0, range.location != NSNotFound else { return range }
            let newLocation = range.location >= editRange.upperBound ? range.location + editDelta : range.location
            let newUpper = range.upperBound >= editRange.upperBound ? range.upperBound + editDelta : range.upperBound
            return NSRange(location: newLocation, length: max(0, newUpper - newLocation))
        }

        // Fast path: an edit confined to the rows of an existing table is bounded
        // by that table (a table ends at a blank line), so it can be windowed to
        // the table block even though its separator line looks like a structural
        // delimiter to the scan below. A table cell commit rewrites the whole
        // block, which would otherwise hit that scan and reparse the entire
        // document on every commit. A NEW separator typed on a non-table line is
        // not confined to existing table rows, so it still falls through to the
        // full reparse the freshly-formed table needs.
        let tableTouched = touchedBlocks(
            intersecting: plannedRange,
            in: sortedBlocks,
            blockIndex: sourceOrderedBlockIndex
        )
        // The SEPARATOR row is excluded from this fast path: it anchors
        // table membership, and runs recompute from raw lines, so editing it
        // can demote rows beyond the contiguous block group the prior model
        // sees (the separator-touch guard below takes the full path).
        // Separator-shape promotion OR demotion of any touched row regroups
        // runs nonlocally; such edits must leave the fast path.
        let touchedRowShapeMismatch = tableTouched.contains { block in
            guard block.kind.isTableRowKind else { return false }
            let mapped = mappedToNewCoordinates(block.sourceRange)
            let probe = min(mapped.location, max(0, nsSource.length - 1))
            var line = nsSource.substring(with: nsSource.lineRange(for: NSRange(location: probe, length: 0)))
            while line.hasSuffix("\n") || line.hasSuffix("\r") { line.removeLast() }
            let separatorCols = MarkdownTableLineClassifier.separatorColumnCount(line)
            if (separatorCols != nil) != (block.kind == .tableSeparatorRow) { return true }
            // A separator that KEEPS its shape but changes COLUMN COUNT can
            // grant header eligibility to the line above (outside the prior
            // table run) or revoke it; an in-place rewrite preserves the
            // count and stays fast.
            if let separatorCols, let priorColumns = block.columnAlignments?.count,
               separatorCols != priorColumns {
                return true
            }
            return false
        }
        if !tableTouched.isEmpty, tableTouched.allSatisfy({ $0.kind.isTableRowKind }),
           !touchedRowShapeMismatch {
            // Clamp FIRST: the mapped table range can exceed the post-edit
            // document length, and every recheck below bails (false) on an
            // out-of-bounds range — silently skipping its protection.
            let tableWindow = mappedToNewCoordinates(tableRange(containing: plannedRange, in: sortedBlocks))
                .clamped(to: fullDocumentRange)
            if tableWindow.location <= plannedRange.location,
               plannedRange.upperBound <= tableWindow.upperBound {
                // A `:`-shaped line just below the table pairs with the
                // table's last line; an edit that dissolves the table hands
                // that line a new partner the window cannot see. The closure
                // can move the window's last line (an indented line under the
                // table joins it), so the neighbor checks run on both windows.
                guard !neighborShapesRequireFullReparse(
                    source: source, window: tableWindow, sortedBlocks: sortedBlocks, mapped: mappedToNewCoordinates
                ), let closed = closedWindow(
                    tableWindow, source: source, sortedBlocks: sortedBlocks,
                    mapped: mappedToNewCoordinates, expandingEmphasisRuns: false, blockIndex: sourceOrderedBlockIndex
                ), !neighborShapesRequireFullReparse(
                    source: source, window: closed, sortedBlocks: sortedBlocks, mapped: mappedToNewCoordinates
                ) else {
                    return fullDocumentRange
                }
                return closed
            }
        }

        if requiresFullDocumentReparse(source: source, touchedRange: plannedRange)
            || followsDefinition(plannedRange, in: nsSource) {
            return fullDocumentRange
        }

        // An alert opener (`> [!NOTE]`-shaped) absorbs the contiguous
        // quote lines BELOW it into one alert block, so an edit that forms
        // or destroys the opener shape restructures lines outside the
        // window. Openers are rare in ordinary typing; full parse is cheap
        // here.
        // Leading front matter forms when an edit between a `---` opener
        // and a later closer removes the last disqualifier (typing on the
        // blank line that kept them apart) — the block materializes from
        // position 0 over lines the window never saw. When the document
        // leads with an opener shape and NO front matter exists yet, any
        // edit in the head region may complete the pairing.
        if editMayFormLeadingFrontMatter(source: source, plannedRange: plannedRange, sortedBlocks: sortedBlocks) {
            return fullDocumentRange
        }

        if editChangesAlertOpenerShape(
            source: source, plannedRange: plannedRange,
            sortedBlocks: sortedBlocks, mapped: mappedToNewCoordinates
        ) {
            return fullDocumentRange
        }

        // An HTML comment pairs `<!--` with `-->` across any number of
        // lines, so a touched line GAINING or carrying either marker can
        // open or close a multi-line comment over lines far outside the
        // window (typing the closer under an unclosed opener swallows
        // everything between). Comment markers are rare in ordinary typing,
        // so the full parse here costs nothing day-to-day.
        if editTouchesCommentMarker(source: source, plannedRange: plannedRange, in: sortedBlocks) {
            return fullDocumentRange
        }

        // Inline code spans pair backtick RUNS across lines, and emphasis
        // delimiters (`*`/`_`) pair across soft line breaks within a
        // paragraph run with flanking rules — so an edit that splits or
        // merges a delimiter run, or changes its flanking (a space typed
        // against one), re-pairs delimiters arbitrarily far outside any
        // window. Editing span CONTENT away from the delimiters stays
        // windowed; only the first keystroke against a marker pays.
        if editTouchesDelimiterRun(source: source, editRange: editRange, editDelta: editDelta) {
            return fullDocumentRange
        }

        // A setext heading fuses a paragraph run with the all-`=`/all-`-`
        // underline below it, so heading FORMATION changes block structure on a
        // line the edit never touched. Two formation shapes need a full reparse:
        // the edit puts an underline-shaped line below a non-blank line, or the
        // edit writes a non-blank line directly above an existing orphan
        // underline. Edits inside an already-formed heading stay windowed — the
        // heading block is boundary-sensitive and is widened below — so both
        // checks skip underline lines that already belong to a heading block.
        if setextFormationRequiresFullReparse(
            source: source,
            touchedRange: plannedRange,
            headingRanges: sortedBlocks.compactMap { block in
                if case .heading = block.kind {
                    mappedToNewCoordinates(block.sourceRange)
                } else {
                    nil
                }
            }
        ) {
            return fullDocumentRange
        }

        // Table FORMATION is the same shape as setext formation: a separator
        // row (`|---|---|`) fuses with pipe-bearing neighbors into a headed
        // or headerless table, so an edit that creates that adjacency changes
        // structure on lines outside any bounded window. Edits inside already-
        // formed tables stay windowed via the block-kind widening.
        // Editing a SEPARATOR row re-evaluates table membership for every
        // row in its run — and runs recompute from raw lines, so demotion
        // can reach rows the prior block model groups differently. The
        // separator is the table's structural anchor; touching it takes the
        // full path (WYSIWYG editing never types on a separator line).
        for block in sortedBlocks where block.kind.isTableRowKind {
            let mapped = mappedToNewCoordinates(block.sourceRange)
            guard mapped.intersects(plannedRange) else { continue }
            let probe = min(mapped.location, max(0, nsSource.length - 1))
            let postLine = nsSource.substring(with: nsSource.lineRange(for: NSRange(location: probe, length: 0)))
            var trimmedLine = postLine
            while trimmedLine.hasSuffix("\n") || trimmedLine.hasSuffix("\r") { trimmedLine.removeLast() }
            let separatorCols = MarkdownTableLineClassifier.separatorColumnCount(trimmedLine)
            let wasSeparator = block.kind == .tableSeparatorRow
            // Separator-shape PROMOTION or DEMOTION of any touched table row
            // regroups runs nonlocally (the separator anchors membership for
            // rows the window never covers); a kept-shape separator whose
            // COLUMN COUNT changed regroups the same way.
            if (separatorCols != nil) != wasSeparator {
                return fullDocumentRange
            }
            if let separatorCols, let priorColumns = block.columnAlignments?.count,
               separatorCols != priorColumns {
                return fullDocumentRange
            }
        }

        if !sortedBlocks.isEmpty, tableFormationRequiresFullReparse(
            source: source,
            touchedRange: plannedRange,
            tableRowRanges: sortedBlocks.compactMap { block in
                block.kind.isTableRowKind ? mappedToNewCoordinates(block.sourceRange) : nil
            }
        ) {
            return fullDocumentRange
        }

        // The text scan above only catches edits whose RESULT still looks like a
        // delimiter. An edit that DESTROYS a fence/math delimiter — e.g. typing
        // in front of a closing ``` so the line reads `x``` — leaves the post-
        // edit line not matching any delimiter prefix, so the scan misses it and
        // the windowed reparse keeps the now-unterminated fence bounded by the
        // old block, leaving every line below it stale. The pre-edit block model
        // still has that line as a delimiter block, so force a full reparse when
        // the edit intersects one. Intersection (not adjacency) keeps ordinary
        // content edits inside a fence on the fast incremental path.
        if editIntersectsStructuralDelimiter(plannedRange, in: sortedBlocks, blockIndex: sourceOrderedBlockIndex) {
            return fullDocumentRange
        }

        // Math blocks (and any fenced construct whose closer is embedded in
        // the block rather than a separate delimiter block) escape the check
        // above: destroying the CLOSING line re-opens the construct, and a
        // window equal to the old block re-closes it at the window edge,
        // leaving everything below stale. An edit touching the FIRST or
        // LAST line of such a block takes the full path; interior content
        // edits stay windowed.
        if editTouchesEmbeddedDelimiterLine(
            source: source,
            plannedRange: plannedRange,
            in: sortedBlocks,
            mapped: mappedToNewCoordinates
        ) {
            return fullDocumentRange
        }

        // A definition list resolves by neighbor dependency — a paragraph above a
        // `: description` becomes a term, an orphan description demotes back to a
        // paragraph. Reparsing one line of the pair in isolation loses that
        // relationship, and the window cannot be widened safely (pre-edit block
        // ranges trail the new source by the edit delta for a neighbor after the
        // edit), so an edit on or beside a definition pair takes a full reparse.
        if editTouchesDefinitionList(plannedRange, in: sortedBlocks)
            || editNeighborsDefinitionShape(source: source, touchedRange: plannedRange) {
            return fullDocumentRange
        }

        // Close the window under every widening rule, to a fixed point: a
        // table-range union can drag it over a fence/math opener, a paragraph
        // run can pull in an indented line whose neighbor is the tail of a
        // comment, and splicing a window that ends mid-block closes the block
        // at the window edge and leaves everything below stale.
        guard let closed = closedWindow(
            plannedRange, source: source, sortedBlocks: sortedBlocks,
            mapped: mappedToNewCoordinates, expandingEmphasisRuns: true, blockIndex: sourceOrderedBlockIndex
        ) else {
            return fullDocumentRange
        }
        plannedRange = closed

        // Definition pairs and setext runs both react to the blockhood of
        // lines at the FINAL window's edges (a dissolved comment's last
        // line fusing with an underline below the window; a `:`-shaped
        // line pairing with the slice's new last line) — cascades the
        // pre-widening checks, which saw only the edit's own neighborhood,
        // cannot anticipate.
        if editNeighborsDefinitionShape(source: source, touchedRange: plannedRange) {
            return fullDocumentRange
        }
        if setextFormationRequiresFullReparse(
            source: source,
            touchedRange: plannedRange,
            headingRanges: sortedBlocks.compactMap { block in
                if case .heading = block.kind {
                    mappedToNewCoordinates(block.sourceRange)
                } else {
                    nil
                }
            }
        ) {
            return fullDocumentRange
        }
        // A table newly formed INSIDE the window extends its run across the
        // window's edges through any pipe-bearing neighbor lines.
        if !sortedBlocks.isEmpty, tableFormationRequiresFullReparse(
            source: source,
            touchedRange: plannedRange,
            tableRowRanges: sortedBlocks.compactMap { block in
                block.kind.isTableRowKind ? mappedToNewCoordinates(block.sourceRange) : nil
            }
        ) {
            return fullDocumentRange
        }

        return plannedRange.clamped(to: fullDocumentRange)
    }

    func touchedBlocks(
        intersecting range: NSRange, in blocks: [MarkdownBlock], blockIndex: MarkdownSourceRangeIndex? = nil
    ) -> [MarkdownBlock] {
        var touched = [MarkdownBlock]()
        let start = max(0, range.location - 2)
        let adjacent = NSRange(location: start, length: range.upperBound + 2 - start)
        let indices = blockIndex?.candidateIndices(touching: adjacent) ?? blocks.indices
        for index in indices {
            let block = blocks[index]
            // Stop only past the adjacency window, not at `range.upperBound`:
            // `isLineAdjacent` accepts a gap of up to 2, so a boundary-sensitive
            // block starting 1-2 units below the range must still reach the
            // adjacency check below. Blocks are source-ordered, so anything
            // beyond the window (and everything after it) cannot be adjacent.
            if block.sourceRange.location > range.upperBound + 2 {
                break
            }
            let touchesBoundarySensitiveBlock = block.kind.requiresBlockBoundaryReparse &&
                block.sourceRange.isLineAdjacent(to: range)
            if block.sourceRange.intersects(range) || touchesBoundarySensitiveBlock {
                touched.append(block)
            }
        }
        return touched
    }

    /// Whether the touched line range intersects a line whose edit can change
    /// structure outside the line itself. Fenced-code and math delimiters can
    /// open or close a multi-line block, reclassifying everything below — and
    /// the post-edit text may no longer match any delimiter prefix, so the text
    /// scan alone misses delimiter-destroying edits. Reference-definition lines
    /// resolve `[text][label]` usages document-wide; the splice reuses usage
    /// spans outside the slice verbatim, so only a full reparse re-resolves
    /// them after the definition changes.
    private func editIntersectsStructuralDelimiter(
        _ range: NSRange, in sortedBlocks: [MarkdownBlock], blockIndex: MarkdownSourceRangeIndex?
    ) -> Bool {
        let indices = blockIndex?.candidateIndices(touching: range) ?? sortedBlocks.indices
        for index in indices {
            let block = sortedBlocks[index]
            if block.sourceRange.location > range.upperBound {
                break
            }
            switch block.kind {
            case .fencedCodeDelimiter, .mathBlockDelimiter, .referenceDefinition:
                if block.sourceRange.intersects(range) {
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    /// Whether the edit can form a setext heading with a line outside the
    /// touched range. `headingRanges` are the pre-edit heading block ranges
    /// mapped into post-edit coordinates; underline lines inside them belong to
    /// an existing heading, which the boundary-sensitive widening already
    /// reparses as a whole.
    func setextFormationRequiresFullReparse(
        source: String,
        touchedRange: NSRange,
        headingRanges: [NSRange]
    ) -> Bool {
        let nsSource = source as NSString
        guard touchedRange.location >= 0, touchedRange.upperBound <= nsSource.length else {
            return false
        }

        func intersectsHeading(_ range: NSRange) -> Bool {
            headingRanges.contains { $0.intersects(range) }
        }

        func trimmedLine(at lineRange: NSRange) -> String {
            nsSource.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var lastTouchedLine = ""
        var location = touchedRange.location
        while location < touchedRange.upperBound {
            let lineRange = nsSource.lineRange(for: NSRange(location: location, length: 0))
            let trimmed = trimmedLine(at: lineRange)
            lastTouchedLine = trimmed
            if isSetextUnderlineShaped(trimmed), lineRange.location > 0 {
                if !intersectsHeading(lineRange) {
                    let previousLineRange = nsSource.lineRange(for: NSRange(
                        location: lineRange.location - 1,
                        length: 0
                    ))
                    if !trimmedLine(at: previousLineRange).isEmpty {
                        return true
                    }
                } else if touchedRange.location > 0 {
                    // The underline belongs to a prior heading, but the edit
                    // (e.g. destroying a `#` run-breaker inside the window)
                    // can extend that heading's run UPWARD past the window
                    // start — same cascade the down-walk branch covers.
                    let aboveLineRange = nsSource.lineRange(
                        for: NSRange(location: touchedRange.location - 1, length: 0)
                    )
                    if !trimmedLine(at: aboveLineRange).isEmpty { return true }
                }
            }
            guard lineRange.upperBound > location else { break }
            location = lineRange.upperBound
        }

        // Walk DOWN the post-edit paragraph run: a setext underline fuses
        // the entire contiguous non-blank run above it, so an edit that
        // re-fuses the run (e.g. destroying a `>` marker that used to split
        // it) changes structure even when the underline sits several lines
        // below the window. Bounded; stops at a blank line or a line that
        // still breaks paragraph runs.
        if !lastTouchedLine.isEmpty {
            var scan = touchedRange.upperBound
            var steps = 0
            while scan < nsSource.length, steps < 64 {
                let lineRange = nsSource.lineRange(for: NSRange(location: scan, length: 0))
                let trimmed = trimmedLine(at: lineRange)
                if trimmed.isEmpty { break }
                if isSetextUnderlineShaped(trimmed) {
                    if !intersectsHeading(lineRange) { return true }
                    // The touched line stood above the heading and can now be its first line.
                    if !intersectsHeading(touchedRange), !lineBreaksParagraphRun(lastTouchedLine) { return true }
                    // The underline already belongs to a heading, but run
                    // fusion can EXTEND that heading upward past the window:
                    // if the line above the touched range is part of the same
                    // non-blank run, the post-edit heading absorbs lines the
                    // widening (which unions only the old block range) never
                    // covers.
                    if touchedRange.location > 0 {
                        let aboveLineRange = nsSource.lineRange(
                            for: NSRange(location: touchedRange.location - 1, length: 0)
                        )
                        if !trimmedLine(at: aboveLineRange).isEmpty { return true }
                    }
                    break
                }
                if lineBreaksParagraphRun(trimmed) { break }
                guard lineRange.upperBound > scan else { break }
                scan = lineRange.upperBound
                steps += 1
            }
        }

        return false
    }

    /// Matches the parser's setext underline acceptance (`setextHeadingLevel`):
    /// a non-empty run of only `=` or only `-`. Indentation is not checked —
    /// treating an indented run as structural merely forces a conservative full
    /// reparse.
    private func isSetextUnderlineShaped(_ trimmedLine: String) -> Bool {
        guard !trimmedLine.isEmpty else { return false }
        return trimmedLine.allSatisfy { $0 == "=" } || trimmedLine.allSatisfy { $0 == "-" }
    }

    private func requiresFullDocumentReparse(source: String, touchedRange: NSRange) -> Bool {
        let nsSource = source as NSString
        guard touchedRange.location >= 0, touchedRange.upperBound <= nsSource.length else {
            return true
        }

        let touchedText = nsSource.substring(with: touchedRange)
        let lines = touchedText.components(separatedBy: .newlines)
        return lines.contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("```")
                || trimmed.hasPrefix("~~~")
                || opensCodeInListItem(line)
                || trimmed == "---"
                || trimmed == "+++"
                || trimmed.hasPrefix("<!--")
                || trimmed.hasPrefix("$$")
                || looksLikeTableBoundary(trimmed)
                || looksLikeReferenceDefinition(trimmed)
        }
    }

    private func opensCodeInListItem(_ line: String) -> Bool {
        guard line.contains("```") || line.contains("~~~") else { return false }
        let source = line as NSString
        let range = NSRange(location: 0, length: source.length)
        return MarkdownListMarkerGeometry(in: source, line: range)
            .flatMap { MarkdownCodeFence(behind: $0, in: source, line: range) } != nil
    }

    /// Shape test for a `[label]: destination` line. Forming a definition
    /// resolves previously-unresolved `[text][label]` usages anywhere in the
    /// document, so it forces a full reparse. Deliberately a superset of the
    /// parser's acceptance (`referenceDefinition(from:)`) — a false positive
    /// merely costs one conservative full reparse.
    private func looksLikeReferenceDefinition(_ trimmedLine: String) -> Bool {
        trimmedLine.hasPrefix("[") && trimmedLine.contains("]:")
    }

    /// The address and the title of a definition can stand on the two lines below its label.
    private func followsDefinition(_ range: NSRange, in source: NSString) -> Bool {
        var start = range.location
        for _ in 0..<2 where start > 0 {
            let line = source.lineRange(for: NSRange(location: start - 1, length: 0))
            let text = source.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return false }
            if looksLikeReferenceDefinition(text) { return true }
            start = line.location
        }
        return false
    }

    private func looksLikeTableBoundary(_ trimmedLine: String) -> Bool {
        guard trimmedLine.contains("|") else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "|-: \t")
        return trimmedLine.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    func tableRange(containing plannedRange: NSRange, in blocks: [MarkdownBlock]) -> NSRange {
        var range = plannedRange
        var didExpand = true

        func isRunTransparent(_ kind: MarkdownBlock.Kind) -> Bool {
            // The parser's table runs continue across excluded containers
            // (an HTML comment between data rows does not end the run), so
            // grouping must hop over them or a window anchored below the
            // container re-parses rows without their separator.
            switch kind {
            case .htmlComment, .htmlBlock:
                return true
            default:
                return false
            }
        }

        while didExpand {
            didExpand = false
            for block in blocks where block.kind.isTableRowKind || isRunTransparent(block.kind) {
                if block.sourceRange.intersects(range) || block.sourceRange.isLineAdjacent(to: range) {
                    let expanded = range.union(block.sourceRange)
                    if expanded != range {
                        range = expanded
                        didExpand = true
                    }
                }
            }
        }

        return range
    }
}

extension MarkdownBlock.Kind {
    var requiresBlockBoundaryReparse: Bool {
        switch self {
        case .heading:
            true
        case .fencedCodeDelimiter, .fencedCodeBlock, .mathBlockDelimiter, .mathBlock:
            true
        case .frontMatter, .htmlComment, .htmlBlock, .referenceDefinition, .footnoteDefinition:
            true
        case .alert:
            true
        case .indentedCodeBlock:
            true
        case .quote, .unorderedListItem, .orderedListItem, .taskListItem:
            false
        case .thematicBreak, .paragraph, .blank:
            false
        case .definitionTerm, .definitionDescription:
            // Cross-line dependency handled by a full reparse instead — see
            // `editTouchesDefinitionList`. Expanding the window to the neighbor
            // here is unsafe because block ranges are in pre-edit coordinates,
            // so a neighbor after the edit point trails the new source by the
            // edit delta and the slice would stop mid-line.
            false
        case .tableOfContents:
            false
        case .tableHeaderRow, .tableSeparatorRow, .tableDataRow:
            true
        }
    }
}

private extension NSRange {
    var upperBound: Int {
        location + length
    }

    func intersects(_ other: NSRange) -> Bool {
        NSIntersectionRange(self, other).length > 0
    }

    func isLineAdjacent(to other: NSRange) -> Bool {
        let gap = if upperBound <= other.location {
            other.location - upperBound
        } else {
            location - other.upperBound
        }
        return (0...2).contains(gap)
    }

    func union(_ other: NSRange) -> NSRange {
        NSUnionRange(self, other)
    }
}

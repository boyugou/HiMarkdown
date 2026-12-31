import MarkdownCore
import PlatformKit

/// Renders a Markdown pipe table written inside a blockquote (`> | a | b |` …) as a grid
/// image, keeping the quote's indent and bar. Renderer-only: it runs as a
/// post-pass over the source-ordered blocks, parses the stripped table rows with
/// the shared table model, rasterizes the same grid image the top-level path
/// uses, installs it as a block-image over the first row's carrier, and collapses
/// the remaining table source — mirroring how a Mermaid diagram is placed. The
/// `.quote` blocks are untouched, so the quote bars still draw, and there is no
/// parser change.
public extension MarkdownAttributeRenderer {
    /// Post-inline corrective re-run of the quoted-table styler, mirroring
    /// `reapplyConcealedTableRowOverrides` for top-level tables: a quoted table's
    /// collapsed cell source can hold inline code / math / image spans that
    /// `applyInlineStyles` re-stamps as overlay glyphs over the concealed rows,
    /// leaking below the grid. Re-running re-applies the concealment (the grid
    /// image is cached, so the carrier re-install is cheap) and strips those
    /// overlays. Source-ordered blocks are required — run detection walks them.
    func reapplyQuotedTableConcealment(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        width: CGFloat,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?,
        sourceOrderedBlocks: [MarkdownBlock]?
    ) {
        styleQuotedTableRuns(
            to: attributed,
            orderedBlocks: sourceOrderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks),
            source: document.source,
            width: width,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo
        )
    }

    func styleQuotedTableRuns(
        to attributed: NSMutableAttributedString,
        orderedBlocks: [MarkdownBlock],
        source: String,
        width: CGFloat,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?
    ) {
        guard width > 0 else { return }
        visitQuotedTables(
            in: orderedBlocks, source: source, restrictedTo: restrictedTo,
            attributed: attributed, presentation: .grid(width: width, policy: visibilityPolicy)
        )
    }

    internal func markQuotedSourceTables(in blocks: [MarkdownBlock], attributed: NSMutableAttributedString) {
        visitQuotedTables(
            in: MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks), source: attributed.string,
            restrictedTo: nil, attributed: attributed, presentation: .source
        )
    }

    private enum TablePresentation {
        case source
        case grid(width: CGFloat, policy: MarkupVisibilityPolicy)
    }

    private func visitQuotedTables(
        in orderedBlocks: [MarkdownBlock], source: String, restrictedTo: NSRange?,
        attributed: NSMutableAttributedString, presentation: TablePresentation
    ) {
        let ns = source as NSString
        // A windowed render only restyles runs that reach the window, and
        // classifying every quote line in the document costs far more than the
        // edit itself, so start at the run that can reach the window start and
        // stop once blocks begin past its end.
        var i = 0
        var windowEnd = Int.max
        if let restrictedTo {
            i = Self.firstBlockIndex(startingAtOrAfter: restrictedTo.location, in: orderedBlocks)
            while i > 0, orderedBlocks[i - 1].kind == .quote { i -= 1 }
            windowEnd = NSMaxRange(restrictedTo)
        }
        while i < orderedBlocks.count, orderedBlocks[i].sourceRange.location <= windowEnd {
            guard orderedBlocks[i].kind == .quote else { i += 1; continue }
            var runEnd = i
            while runEnd < orderedBlocks.count, orderedBlocks[runEnd].kind == .quote { runEnd += 1 }
            styleQuotedTablesInRun(
                orderedBlocks,
                from: i,
                to: runEnd,
                attributed: attributed,
                source: ns,
                presentation: presentation,
                restrictedTo: restrictedTo
            )
            i = runEnd
        }
    }

    /// Index of the first block starting at or after `location`; `blocks` is
    /// source-ordered.
    static func firstBlockIndex(startingAtOrAfter location: Int, in blocks: [MarkdownBlock]) -> Int {
        var low = 0
        var high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if blocks[middle].sourceRange.location < location { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func styleQuotedTablesInRun(
        _ blocks: [MarkdownBlock], from runStart: Int, to runEnd: Int,
        attributed: NSMutableAttributedString, source ns: NSString,
        presentation: TablePresentation, restrictedTo: NSRange?
    ) {
        var j = runStart
        while j < runEnd {
            guard let row = quotedTableRow(blocks[j], ns),
                  MarkdownTableLineClassifier.isTableContinuationLine(ns.substring(with: row.body))
            else { j += 1; continue }
            var k = j
            while k < runEnd, let next = quotedTableRow(blocks[k], ns), next.depth == row.depth,
                  MarkdownTableLineClassifier.isTableContinuationLine(ns.substring(with: next.body)) { k += 1 }
            applyQuotedTable(
                blocks,
                start: j,
                end: k,
                attributed: attributed,
                source: ns,
                presentation: presentation,
                restrictedTo: restrictedTo
            )
            j = k
        }
    }

    private func applyQuotedTable(
        _ blocks: [MarkdownBlock], start: Int, end: Int,
        attributed: NSMutableAttributedString, source ns: NSString,
        presentation: TablePresentation, restrictedTo: NSRange?
    ) {
        guard end - start >= 2 else { return }
        let sourceEnd = NSMaxRange(blocks[end - 1].sourceRange)
        let candidate = NSRange(
            location: blocks[start].sourceRange.location,
            length: sourceEnd - blocks[start].sourceRange.location
        )
        if let restrictedTo, !MarkdownRenderRange.intersects(candidate, restrictedTo) { return }

        var rows: [String] = []
        var rowStarts: [Int] = []
        var offset = 0
        for index in start..<end {
            guard let content = quotedTableRow(blocks[index], ns) else { return }
            let row = ns.substring(with: content.body)
            rows.append(row)
            rowStarts.append(offset)
            offset += row.utf16.count + 1
        }
        // A quote line with a pipe can precede the real table. Let the shared
        // parser find the header or separator, then use that source block.
        guard let lastRow = rowStarts.last,
              let table = MarkdownTableModel.parseTableBlock(
                  text: rows.joined(separator: "\n"),
                  cursorLocation: lastRow,
                  allowHeaderless: true
              ),
              let firstRow = rowStarts.firstIndex(of: table.blockRange.location) else { return }
        let firstBlock = blocks[start + firstRow]
        let tableRange = NSRange(
            location: firstBlock.sourceRange.location,
            length: sourceEnd - firstBlock.sourceRange.location
        )
        if let restrictedTo, !MarkdownRenderRange.intersects(tableRange, restrictedTo) { return }
        guard case let .grid(width, visibilityPolicy) = presentation else {
            attributed.addAttribute(.hiMarkdownSourceTable, value: true, range: tableRange)
            return
        }
        attributed.addAttribute(.hiMarkdownQuotedTableSource, value: true, range: tableRange)
        if visibilityPolicy.showsLiteralTable(tableRange) {
            attributed.addAttribute(.hiMarkdownLiteralTable, value: true, range: tableRange)
            return
        }
        #if !os(macOS)
        // A caret in the document text view still reveals the quoted source.
        // The in-place cell editor manages its own selection.
        guard !visibilityPolicy.activeRanges.contains(where: {
            $0.length == 0 && NSLocationInRange($0.location, tableRange)
        }) else { return }
        #endif
        let alignments = parser.parseColumnAlignments(rows[firstRow + (table.isHeaderless ? 0 : 1)])
        let depth = MarkdownBlockquote.markerRun(atLineStart: firstBlock.sourceRange.location, in: ns).depth
        var lists = MarkdownListIndent.DepthResolver(source: ns)
        let quoteIndent = metrics.quoteTextIndent(
            ofLineAt: firstBlock.sourceRange.location, depth: max(1, depth), source: ns, lists: &lists
        )
        let target = width - quoteIndent
        guard target > 0,
              let content = forCells(ofTableAt: tableRange.location).tableGridContent(
                  cells: table.cells,
                  alignments: alignments,
                  contentWidth: target,
                  isHeaderless: table.isHeaderless
              ) else { return }
        guard let carrier = quotedTableRow(firstBlock, ns)?.body, carrier.length > 0 else { return }
        let full = attributed.length
        let carrierStart = carrier.location
        guard carrierStart < full else { return }

        let drawSize = blockImageDrawSize(size: content.size, maxWidth: target)
        let anchor = NSMutableParagraphStyle()
        anchor.lineBreakMode = .byClipping
        anchor.maximumLineHeight = drawSize.height
        anchor.minimumLineHeight = drawSize.height
        anchor.headIndent = quoteIndent
        anchor.firstLineHeadIndent = quoteIndent
        let editableCells = MarkdownBlockImageGlyph.TableCells(
            rows: table.cells,
            alignments: alignments,
            isHeaderless: table.isHeaderless
        )
        attributed.addAttribute(.hiMarkdownRenderedTable, value: true, range: tableRange)
        attributed.addAttributes([
            // Frozen like a top-level table grid: the caret steps over the whole
            // quoted table in one arrow press instead of trapping among its
            // concealed `>`-prefixed rows.
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(
                table: content, drawSize: drawSize, cells: editableCells
            ),
            .foregroundColor: PlatformColor.clear,
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .paragraphStyle: anchor
        ], range: MarkdownRenderRange.firstCharacter(of: carrier, in: ns))
        let restStart = MarkdownRenderRange.afterFirstCharacter(of: carrier, in: ns).location
        let restEnd = min(NSMaxRange(blocks[end - 1].sourceRange), full)
        if restStart < restEnd {
            let rest = NSRange(location: restStart, length: restEnd - restStart)
            let collapsed = NSMutableParagraphStyle()
            collapsed.maximumLineHeight = 0.01
            collapsed.minimumLineHeight = 0.01
            // Drop overlay glyph markers from the concealed cell source, exactly as
            // the top-level path does in `applyTableRowConcealment`: a cell holding
            // `\`code\``, `$math$`, or an inline image otherwise paints its overlay
            // glyph at natural size below the collapsed grid (the glyph drawers
            // ignore the 0.01pt line height). The cell text is already drawn inside
            // the grid raster, so these in-storage overlays are pure duplicates.
            // `styleQuotedTableRuns` re-runs after inline styling (see `render`), so
            // this strip wins over `applyInlineStyles` re-stamping the overlays.
            for fill in NSAttributedString.Key.hiMarkdownTextFills { attributed.removeAttribute(fill, range: rest) }
            attributed.removeAttribute(.hiMarkdownInlineImageGlyph, range: rest)
            attributed.removeAttribute(.hiMarkdownImagePreview, range: rest)
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .paragraphStyle: collapsed
            ], range: rest)
        }
        // Give TextKit one paragraph style from the first quote marker through
        // the line terminator. The collapsed characters after the carrier still
        // share this line; giving them a second style moves the grid on relayout.
        let headerLine = ns.lineRange(for: NSRange(location: firstBlock.sourceRange.location, length: 0))
        attributed.addAttribute(
            .paragraphStyle,
            value: anchor,
            range: NSIntersectionRange(headerLine, NSRange(location: 0, length: full))
        )
    }

    /// The source range of the quoted pipe table (two or more table rows inside one quote
    /// run) that `probe` touches, or nil. A caret anywhere in it presents the whole table as
    /// source, so a windowed render must cover every row both when the caret enters and when
    /// it leaves: the first row carries the grid image.
    func quotedTableRange(containing probe: NSRange, orderedBlocks: [MarkdownBlock], source ns: NSString) -> NSRange? {
        var index = max(0, Self.firstBlockIndex(startingAtOrAfter: probe.location, in: orderedBlocks) - 1)
        while index < orderedBlocks.count, orderedBlocks[index].sourceRange.location <= NSMaxRange(probe) {
            let block = orderedBlocks[index]
            if block.kind == .quote, NSMaxRange(block.sourceRange) >= probe.location,
               let range = quotedTableRange(around: index, in: orderedBlocks, source: ns) {
                return range
            }
            index += 1
        }
        return nil
    }

    /// The quoted lines above and below the edited `lines` that can be rows of one table with
    /// them. They change their look when the edit completes the table or breaks it.
    func quotedTableRows(
        besideEditIn lines: NSRange,
        orderedBlocks blocks: [MarkdownBlock],
        source ns: NSString
    ) -> [NSRange] {
        func rows(from start: Int, step: Int) -> NSRange? {
            var index = start
            var depth: Int?
            var result: NSRange?
            while blocks.indices.contains(index), let row = quotedTableRow(blocks[index], ns),
                  row.depth == depth ?? row.depth,
                  MarkdownTableLineClassifier.isTableContinuationLine(ns.substring(with: row.body)) {
                depth = row.depth
                result = result.map { NSUnionRange($0, blocks[index].sourceRange) } ?? blocks[index].sourceRange
                index += step
            }
            return result
        }
        let first = Self.firstBlockIndex(startingAtOrAfter: lines.location, in: blocks)
        let next = Self.firstBlockIndex(startingAtOrAfter: NSMaxRange(lines), in: blocks)
        return [rows(from: first - 1, step: -1), rows(from: next, step: 1)].compactMap { $0 }
    }

    private func quotedTableRange(around index: Int, in blocks: [MarkdownBlock], source ns: NSString) -> NSRange? {
        guard let row = quotedTableRow(blocks[index], ns) else { return nil }
        func isTableRow(_ i: Int) -> Bool {
            guard let adjacent = quotedTableRow(blocks[i], ns), adjacent.depth == row.depth else { return false }
            return MarkdownTableLineClassifier.isTableContinuationLine(ns.substring(with: adjacent.body))
        }
        guard isTableRow(index) else { return nil }
        var first = index
        while first > 0, isTableRow(first - 1) { first -= 1 }
        var last = index
        while last + 1 < blocks.count, isTableRow(last + 1) { last += 1 }
        guard last > first else { return nil }
        return NSRange(
            location: blocks[first].sourceRange.location,
            length: NSMaxRange(blocks[last].sourceRange) - blocks[first].sourceRange.location
        )
    }

    private func quotedTableRow(_ block: MarkdownBlock, _ ns: NSString) -> (body: NSRange, depth: Int)? {
        guard block.kind == .quote, block.quotedCodeRanges.isEmpty else { return nil }
        let marker = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: ns)
        let innerStart = NSMaxRange(marker.range)
        let lineEnd = NSMaxRange(block.sourceRange)
        guard innerStart <= lineEnd, lineEnd <= ns.length else { return nil }
        return (NSRange(location: innerStart, length: lineEnd - innerStart), marker.depth)
    }
}

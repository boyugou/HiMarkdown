import PlatformKit
import MarkdownCore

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
            styleQuotedTablesInRun(orderedBlocks, from: i, to: runEnd, attributed: attributed, source: ns, width: width, visibilityPolicy: visibilityPolicy, restrictedTo: restrictedTo)
            i = runEnd
        }
    }

    /// Index of the first block starting at or after `location`; `blocks` is
    /// source-ordered.
    private static func firstBlockIndex(startingAtOrAfter location: Int, in blocks: [MarkdownBlock]) -> Int {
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
        attributed: NSMutableAttributedString, source ns: NSString, width: CGFloat,
        visibilityPolicy: MarkupVisibilityPolicy, restrictedTo: NSRange?
    ) {
        var j = runStart
        while j < runEnd {
            guard let inner = quotedTableInnerRange(blocks[j], ns),
                  MarkdownTableModel.isTableRow(ns.substring(with: inner)) else { j += 1; continue }
            var k = j
            while k < runEnd, let innerK = quotedTableInnerRange(blocks[k], ns),
                  MarkdownTableModel.isTableRow(ns.substring(with: innerK)) { k += 1 }
            applyQuotedTable(blocks, start: j, end: k, attributed: attributed, source: ns, width: width, visibilityPolicy: visibilityPolicy, restrictedTo: restrictedTo)
            j = k
        }
    }

    private func applyQuotedTable(
        _ blocks: [MarkdownBlock], start: Int, end: Int,
        attributed: NSMutableAttributedString, source ns: NSString, width: CGFloat,
        visibilityPolicy: MarkupVisibilityPolicy, restrictedTo: NSRange?
    ) {
        guard end - start >= 2 else { return }
        let tableRange = NSRange(location: blocks[start].sourceRange.location,
                                 length: NSMaxRange(blocks[end - 1].sourceRange) - blocks[start].sourceRange.location)
        // Reveal the editable source instead of the frozen grid while the
        // caret/selection is inside — exactly how a math block or Mermaid
        // diagram reveals its source on caret entry. Leaving concealment
        // untouched here means the block stays whatever `.quote` styling the
        // main loop already applied (plain, visibly-editable quoted text).
        guard !visibilityPolicy.isRangeActive(tableRange) else { return }
        if let restrictedTo, !MarkdownRenderRange.intersects(tableRange, restrictedTo) { return }
        var stripped = ""
        var separatorLine: String?
        for idx in start..<end {
            guard let inner = quotedTableInnerRange(blocks[idx], ns) else { return }
            let line = ns.substring(with: inner)
            stripped += (idx > start ? "\n" : "") + line
            if separatorLine == nil, MarkdownTableLineClassifier.isSeparatorShaped(line) { separatorLine = line }
        }
        guard let separator = separatorLine,
              let table = MarkdownTableModel.parseTableBlock(text: stripped, cursorLocation: 0, allowHeaderless: true) else { return }
        let alignments = parser.parseColumnAlignments(separator)
        let depth = MarkdownBlockquote.markerRun(atLineStart: blocks[start].sourceRange.location, in: ns).depth
        let quoteIndent = MarkdownAttributeRenderer.quoteIndentStep * CGFloat(max(1, depth))
        let target = max(200, width - quoteIndent - 16)
        guard let image = tableGridImage(cells: table.cells, alignments: alignments, contentWidth: target,
                                         isHeaderless: table.isHeaderless) else { return }
        guard let carrier = quotedTableInnerRange(blocks[start], ns), carrier.length > 0 else { return }
        let full = attributed.length
        let carrierStart = carrier.location
        guard carrierStart < full else { return }

        let drawSize = blockImageDrawSize(image: image, maxWidth: target)
        let anchor = NSMutableParagraphStyle()
        anchor.lineBreakMode = .byClipping
        anchor.maximumLineHeight = drawSize.height
        anchor.minimumLineHeight = drawSize.height
        anchor.headIndent = quoteIndent
        anchor.firstLineHeadIndent = quoteIndent
        anchor.paragraphSpacingBefore = CGFloat(settings.bodyFontSize) * 0.5
        attributed.addAttributes([
            // Frozen like a top-level table grid: the caret steps over the whole
            // quoted table in one arrow press instead of trapping among its
            // concealed `>`-prefixed rows. The editor's `frozenQuotedTableBlock`
            // reads this flag to drive the skip.
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(image: image, drawSize: drawSize, alignment: .leading, caretSkipsBlock: true),
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: max(1, drawSize.height)),
            .paragraphStyle: anchor
        ], range: NSRange(location: carrierStart, length: 1))
        // The line's paragraph style is taken from its FIRST character — here the
        // concealed `>` marker, which carries the normal quote paragraph style. So
        // apply the anchor (maximumLineHeight = image height) to the whole quote
        // line; otherwise the line-height cap is ignored and the huge carrier font
        // balloons the line ~1.15x past the image, adding a phantom gap below the
        // table. (A top-level table's carrier IS the first character, so it never
        // hit this.)
        let headerLine = NSIntersectionRange(blocks[start].sourceRange, NSRange(location: 0, length: full))
        if headerLine.length > 0 {
            attributed.addAttribute(.paragraphStyle, value: anchor, range: headerLine)
        }

        let restStart = carrierStart + 1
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
            attributed.removeAttribute(.hiMarkdownInlineCode, range: rest)
            attributed.removeAttribute(.hiMarkdownInlineImageGlyph, range: rest)
            attributed.removeAttribute(.hiMarkdownImagePreview, range: rest)
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .paragraphStyle: collapsed
            ], range: rest)
        }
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

    private func quotedTableRange(around index: Int, in blocks: [MarkdownBlock], source ns: NSString) -> NSRange? {
        func isTableRow(_ i: Int) -> Bool {
            guard let inner = quotedTableInnerRange(blocks[i], ns) else { return false }
            return MarkdownTableModel.isTableRow(ns.substring(with: inner))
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

    private func quotedTableInnerRange(_ block: MarkdownBlock, _ ns: NSString) -> NSRange? {

        guard block.kind == .quote else { return nil }
        let marker = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: ns)
        let innerStart = NSMaxRange(marker.range)
        let lineEnd = NSMaxRange(block.sourceRange)
        guard innerStart <= lineEnd, lineEnd <= ns.length else { return nil }
        return NSRange(location: innerStart, length: lineEnd - innerStart)
    }
}

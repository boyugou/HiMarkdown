import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// The source view for an exact table match keeps every character visible.
    /// In particular, quote prefixes and inline image/formatting syntax must
    /// have real glyphs for the native Find indicator to measure.
    func applyTableSourceSelectionPresentation(
        to attributed: NSMutableAttributedString,
        source: String,
        restrictedTo: NSRange?
    ) {
        let whole = NSRange(location: 0, length: attributed.length)
        let scan = restrictedTo.map { NSIntersectionRange($0, whole) } ?? whole
        guard scan.length > 0 else { return }
        let source = source as NSString
        attributed.enumerateAttribute(.hiMarkdownLiteralTable, in: scan) { value, range, _ in
            guard value != nil else { return }
            let row = source.lineRange(for: NSRange(location: range.location, length: 0))
            let depth = MarkdownBlockquote.markerRun(atLineStart: row.location, in: source).depth
            var attributes = sourceTypingAttributes(
                gutterWidth: CGFloat(metrics.visibleQuoteDepth(depth)) * metrics
                    .quoteIndent
            )
            attributes[.hiMarkdownLiteralTable] = true
            attributed.setAttributes(attributes, range: range)
        }
    }

    /// Row-only concealment coverage for partial renders. Unlike
    /// `TableGridPlan`, this never builds grid images; it only answers which
    /// already-rendered table rows need to stay collapsed after inline styling.
    struct TableRowCoveragePlan {
        var carrierLocations: Set<Int> = []
        var coveredRowLocations: Set<Int> = []

        init() {}

        init(gridPlan: TableGridPlan) {
            carrierLocations = Set(gridPlan.attachmentByHeaderLocation.keys)
            coveredRowLocations = gridPlan.coveredRowLocations
        }
    }

    func concealedTableRowCoverage(
        blocks: [MarkdownBlock],
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?
    ) -> TableRowCoveragePlan {
        guard let restrictedTo else {
            let gridPlan = tableGridPlan(
                blocks: blocks,
                source: source,
                visibilityPolicy: visibilityPolicy,
                restrictedTo: nil
            )
            return TableRowCoveragePlan(gridPlan: gridPlan)
        }

        var plan = TableRowCoveragePlan()
        for run in tableRuns(in: blocks) where run.rows.contains(where: { isRowCoverageCandidate(
            $0,
            restrictedTo: restrictedTo
        ) }) {
            guard let table = MarkdownTableModel.parseTableBlock(
                text: source,
                cursorLocation: run.carrier.sourceRange.location,
                allowHeaderless: run.allowHeaderless
            ) else {
                continue
            }
            guard !visibilityPolicy.showsLiteralTable(table.blockRange) else { continue }
            // For a headerless run the parse anchors on the separator carrier; the
            // dedup guard keeps only that anchoring (mirrors `addGrid`), so a
            // standard table parsed from the same spot is not double-covered.
            if run.allowHeaderless, table.blockRange.location != run.carrier.sourceRange.location { continue }
            // Rows stay editable when the grid cannot be laid out. Use the
            // same geometry limits as the carrier so no source disappears.
            guard forCells(ofTableAt: table.blockRange.location).canRenderTableGrid(
                cells: table.cells,
                alignments: run.carrier.columnAlignments ?? [],
                contentWidth: 0,
                isHeaderless: table.isHeaderless
            ) else { continue }
            plan.carrierLocations.insert(run.carrier.sourceRange.location)
            addCoveredRows(from: run.rows, carrier: run.carrier, to: &plan)
        }
        return plan
    }

    /// Re-applies concealment after inline styles so cell-internal spans do not
    /// re-expose raw table source over the rendered grid.
    func reapplyConcealedTableRowOverrides(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        visibilityPolicy: MarkupVisibilityPolicy,
        source: String,
        restrictedTo: NSRange?,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        precomputedTablePlan: TableGridPlan? = nil
    ) {
        let plan = precomputedTablePlan.map(TableRowCoveragePlan.init(gridPlan:))
            ?? concealedTableRowCoverage(
                blocks: document.blocks,
                source: source,
                visibilityPolicy: visibilityPolicy,
                restrictedTo: restrictedTo
            )
        if plan.coveredRowLocations.isEmpty && plan.carrierLocations.isEmpty { return }

        let blocksForConcealment = sourceOrderedBlocks
            ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        for block in blocksForConcealment {
            if let restrictedTo, block.sourceRange.location > NSMaxRange(restrictedTo) { break }
            switch block.kind {
            case .tableHeaderRow, .tableSeparatorRow:
                if let restrictedTo, !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
                if plan.carrierLocations.contains(block.sourceRange.location) {
                    applyTableRowConcealment(
                        to: attributed,
                        range: MarkdownRenderRange.afterFirstCharacter(
                            of: block.sourceRange,
                            in: attributed.string as NSString
                        )
                    )
                } else if plan.coveredRowLocations.contains(block.sourceRange.location) {
                    applyTableRowConcealment(to: attributed, range: block.sourceRange)
                }
            case .tableDataRow:
                if let restrictedTo, !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
                if plan.coveredRowLocations.contains(block.sourceRange.location) {
                    applyTableRowConcealment(to: attributed, range: block.sourceRange)
                }
            default:
                continue
            }
        }
    }

    private func isRowCoverageCandidate(_ block: MarkdownBlock, restrictedTo: NSRange) -> Bool {
        isTableRow(block.kind) && MarkdownRenderRange.intersects(block.sourceRange, restrictedTo)
    }

    private func addCoveredRows(
        from rows: [MarkdownBlock],
        carrier: MarkdownBlock,
        to plan: inout TableRowCoveragePlan
    ) {
        for block in rows where block.sourceRange.location != carrier.sourceRange.location {
            plan.coveredRowLocations.insert(block.sourceRange.location)
        }
    }

    /// Collapses one table row's source range to zero-height clear text.
    func applyTableRowConcealment(to attributed: NSMutableAttributedString, range: NSRange) {
        guard range.length > 0, NSMaxRange(range) <= attributed.length else { return }
        let collapsed = NSMutableParagraphStyle()
        collapsed.lineBreakMode = .byCharWrapping
        collapsed.maximumLineHeight = 0.01
        collapsed.minimumLineHeight = 0.01
        // Drop overlay glyph markers whose drawing is independent of the line's
        // collapsed height/font, so they don't paint into the gap below the grid
        // image. The row's own cell text is already re-rendered inside the grid
        // raster (`styledTableCell`), so these in-storage overlays for the
        // concealed source are pure duplicates here:
        //   - `.hiMarkdownTextFills` mark text with a color behind it.
        //   - `.hiMarkdownInlineImageGlyph` draws inline math / inline-image
        //     glyphs at their natural size regardless of the 0.01pt line, leaking
        //     e.g. a `$a^2$` cell's typeset image below the table.
        //   - `.hiMarkdownImagePreview` draws an inline image preview the same way.
        for fill in NSAttributedString.Key.hiMarkdownTextFills { attributed.removeAttribute(fill, range: range) }
        attributed.removeAttribute(.hiMarkdownInlineImageGlyph, range: range)
        attributed.removeAttribute(.hiMarkdownImagePreview, range: range)
        attributed.addAttributes([
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: 1),
            .paragraphStyle: collapsed
        ], range: range)
    }
}

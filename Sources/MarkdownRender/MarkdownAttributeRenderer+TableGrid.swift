import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// In-editor table rendering plan: which header rows get a grid-image
    /// attachment, and which separator/data rows their grid covers.
    ///
    /// A table is frozen-presentation: in WYSIWYG it always renders as a grid
    /// (painted in slices if tall), regardless of caret
    /// position. Cells are edited in place (click a cell, Tab between cells, Tab
    /// past the last cell appends a row) and structure is changed via the table
    /// toolbar. An exact partial selection or an over-wide table
    /// uses editable pipe source. A table grid depends only on its own rows,
    /// so it never goes stale relative to the rest of the document.
    struct TableGridPlan {
        struct Attachment {
            let fullRange: NSRange
            let content: MarkdownTableGridContent
            let displayWidth: CGFloat
            let cells: MarkdownBlockImageGlyph.TableCells
        }

        var attachmentByHeaderLocation: [Int: Attachment] = [:]
        var coveredRowLocations: Set<Int> = []
        var renderedRanges: [NSRange] = []
        var literalTableRanges: [NSRange] = []

        func applyPresentationMarkers(to attributed: NSMutableAttributedString) {
            for range in renderedRanges {
                attributed.addAttribute(.hiMarkdownRenderedTable, value: true, range: range)
            }
            for range in literalTableRanges {
                attributed.addAttribute(.hiMarkdownLiteralTable, value: true, range: range)
            }
        }
    }

    /// `width` is the text column width the table should fill; pass `0` (the
    /// default) when only row-coverage is needed and the grid image is discarded
    /// (see `reapplyConcealedTableRowOverrides`), which skips full-width sizing.
    func tableGridPlan(
        blocks: [MarkdownBlock],
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?,
        width: CGFloat = 0
    ) -> TableGridPlan {
        var plan = TableGridPlan()
        var lists = MarkdownListIndent.DepthResolver(source: source as NSString)
        for run in tableRuns(in: blocks) {
            // Under a partial render, the plan only needs tables whose carrier
            // or covered rows intersect the application window. Tables entirely
            // outside it keep their prior storage attributes, so reparsing them
            // here is wasted work on selection/edit renders in long documents.
            if let restrictedTo, !tableRun(run, intersects: restrictedTo) {
                continue
            }
            // A table in a list item is as wide as the item's text.
            let indent = width > 0 ? itemIndent(of: run.carrier, source: source as NSString, lists: &lists) : 0
            addGrid(
                run: run,
                source: source,
                visibilityPolicy: visibilityPolicy,
                restrictedTo: restrictedTo,
                width: width > 0 ? max(1, width - indent) : 0,
                plan: &plan
            )
        }
        return plan
    }

    /// Builds a grid attachment for one table anchored on `carrier` (the header
    /// row, or the separator row for a headerless table) and records the rows it
    /// covers. For a headerless carrier, a standard table parsed from the same
    /// location starts *above* the separator (at its header), so the
    /// `blockRange.location == carrier.location` check skips standard tables and
    /// keeps only genuinely headerless ones — preventing double-processing.
    private func addGrid(
        run: TableRun,
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?,
        width: CGFloat,
        plan: inout TableGridPlan
    ) {
        guard let table = MarkdownTableModel.parseTableBlock(
            text: source,
            cursorLocation: run.carrier.sourceRange.location,
            allowHeaderless: run.allowHeaderless
        ) else { return }
        if run.allowHeaderless, table.blockRange.location != run.carrier.sourceRange.location { return }
        addGrid(
            carrier: run.carrier,
            table: table,
            rows: run.rows,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo,
            width: width,
            plan: &plan
        )
    }

    private func addGrid(
        carrier: MarkdownBlock,
        table: MarkdownTableModel.TableBlock,
        rows: [MarkdownBlock],
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?,
        width: CGFloat,
        plan: inout TableGridPlan
    ) {
        // Every table — headed or headerless — is frozen-presentation: in WYSIWYG
        // it always renders as its grid and never reverts to pipe source under the
        // caret (removing the whole "click reverts the grid to source" defect
        // family). Cells are edited in place (a headerless table has no header
        // band, but its data cells are just as editable); raw source is reached
        // through Source Code Mode.
        // A find match (a non-zero selection entirely inside the table)
        // would otherwise sit invisibly in rows collapsed to 0.01 pt under
        // the grid: NSTextFinder reports "1 of N" for a selection the user
        // cannot see, and typing replaces hidden source. Present the table
        // as styled source while such a selection is inside it.
        if visibilityPolicy.showsLiteralTable(table.blockRange) {
            plan.literalTableRanges.append(table.blockRange)
            return
        }

        // Fill the text column the table sits in. A small floor keeps very
        // narrow editors usable.
        // `width == 0` (row-coverage-only plans) skips full-width sizing.
        // Whole points keep the grid at its own resolution.
        let columnWidth = floor(width - 2 * MarkdownBlockMetrics.columnMargin)
        let target: CGFloat = width > 0 ? max(280, columnWidth) : 0

        let alignments = carrier.columnAlignments ?? []
        let cellRenderer = forCells(ofTableAt: table.blockRange.location)
        if let restrictedTo, !MarkdownRenderRange.intersects(carrier.sourceRange, restrictedTo) {
            // The carrier stays in storage. Only determine whether rows in the
            // style window should remain concealed, without producing an image.
            guard cellRenderer.canRenderTableGrid(
                cells: table.cells,
                alignments: alignments,
                contentWidth: target,
                isHeaderless: table.isHeaderless
            ) else { return }
        } else {
            guard let content = cellRenderer.tableGridContent(
                cells: table.cells,
                alignments: alignments,
                contentWidth: target,
                isHeaderless: table.isHeaderless
            ) else { return }
            // The layout has a quality floor, but the displayed grid still fits
            // the actual text column. A zero width requests the intrinsic size.
            let availableWidth = width > 0 ? columnWidth : content.size.width
            let displayWidth = min(availableWidth, content.size.width)
            plan.attachmentByHeaderLocation[carrier.sourceRange.location] = TableGridPlan.Attachment(
                fullRange: table.blockRange, content: content, displayWidth: displayWidth,
                cells: MarkdownBlockImageGlyph.TableCells(
                    rows: table.cells,
                    alignments: alignments,
                    isHeaderless: table.isHeaderless
                )
            )
        }

        plan.renderedRanges.append(table.blockRange)
        // Collapse the data rows only once the grid is known to fit.
        for block in rows where block.sourceRange.location != carrier.sourceRange.location {
            plan.coveredRowLocations.insert(block.sourceRange.location)
        }
    }

    private func tableRun(_ run: TableRun, intersects restrictedTo: NSRange) -> Bool {
        run.rows.contains { MarkdownRenderRange.intersects($0.sourceRange, restrictedTo) }
    }
}

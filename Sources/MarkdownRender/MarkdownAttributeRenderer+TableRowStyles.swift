import MarkdownCore
import PlatformKit

/// Per-row style application for table rows (header, separator, data) and the
/// grid-attachment installer.
/// `TableGridPlan` (built by `tableGridPlan` in the sibling file) is the shared
/// input every styler below reads.
public extension MarkdownAttributeRenderer {
    /// Styles a `.tableHeaderRow`: installs the grid image when this row is
    /// the table's carrier (standard table), collapses its own range when this
    /// row is covered by another table's grid, otherwise styles the editable
    /// pipe source.
    func applyTableHeaderRow(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        plan: TableGridPlan
    ) {
        if let grid = plan.attachmentByHeaderLocation[block.sourceRange.location] {
            applyTableGridAttachment(
                to: attributed,
                carrierRange: grid.fullRange,
                content: grid.content,
                maxWidth: grid.displayWidth,
                cells: grid.cells
            )
        } else if plan.coveredRowLocations.contains(block.sourceRange.location) {
            applyTableRowConcealment(to: attributed, range: block.sourceRange)
        } else {
            attributed.addAttributes([
                .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .semibold),
                .foregroundColor: settings.palette.color(.text)
            ], range: block.sourceRange)
            applyTableCellAlignment(to: attributed, block: block, source: source)
            reserveActiveTableToolbarSpace(to: attributed, firstRowRange: block.sourceRange)
        }
    }

    /// Styles a `.tableSeparatorRow`. A headerless table's separator carries
    /// the grid attachment in place of a header row (see `tableGridPlan`); for
    /// concealed standard tables the separator is a covered row that collapses
    /// to zero height; otherwise it is styled as the editable pipe source.
    func applyTableSeparatorRow(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        plan: TableGridPlan
    ) {
        if let grid = plan.attachmentByHeaderLocation[block.sourceRange.location] {
            applyTableGridAttachment(
                to: attributed,
                carrierRange: grid.fullRange,
                content: grid.content,
                maxWidth: grid.displayWidth,
                cells: grid.cells
            )
        } else if plan.coveredRowLocations.contains(block.sourceRange.location) {
            applyTableRowConcealment(to: attributed, range: block.sourceRange)
        } else {
            attributed.addAttributes([
                .font: PlatformFont.monospacedSystemFont(
                    ofSize: CGFloat(settings.bodyFontSize - 1.5),
                    weight: .regular
                ),
                .foregroundColor: settings.palette.color(.secondaryText)
            ], range: block.sourceRange)
        }
    }

    /// Styles a `.tableDataRow`: concealed (collapsed to zero height) when its
    /// table is concealed, plain cell alignment otherwise.
    func applyTableDataRow(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        plan: TableGridPlan
    ) {
        if plan.coveredRowLocations.contains(block.sourceRange.location) {
            applyTableRowConcealment(to: attributed, range: block.sourceRange)
        } else {
            applyTableCellAlignment(to: attributed, block: block, source: source)
        }
    }

    /// Installs the grid image at the table's carrier-row first character and
    /// collapses the rest of that carrier row.
    ///
    /// Concealment of the OTHER rows of the table (separator, data) is a
    /// per-row responsibility applied from `applyBlockStyles` — see
    /// `applyTableRowConcealment`. It must stay separate from attachment
    /// placement: a partial-render window covering only data rows (carrier
    /// outside the window) must still conceal those rows, or their text
    /// re-emerges under the still-present attachment image.
    func applyTableGridAttachment(
        to attributed: NSMutableAttributedString,
        carrierRange: NSRange,
        image: PlatformImage,
        layout: MarkdownTableGridLayout,
        maxWidth: CGFloat
    ) {
        applyTableGridAttachment(
            to: attributed,
            carrierRange: carrierRange,
            content: .raster(image, layout),
            maxWidth: maxWidth,
            cells: nil
        )
    }

    private func applyTableGridAttachment(
        to attributed: NSMutableAttributedString,
        carrierRange: NSRange,
        content: MarkdownTableGridContent,
        maxWidth: CGFloat,
        cells: MarkdownBlockImageGlyph.TableCells?
    ) {
        guard carrierRange.length > 0, NSMaxRange(carrierRange) <= attributed.length else { return }
        let drawSize = blockImageDrawSize(size: content.size, maxWidth: maxWidth > 0 ? maxWidth : 680)
        // Reserve the grid in the paragraph, keeping the carrier's text
        // metrics independent of the number of rows in the table.
        // NSTextAttachment cannot be used — TextKit 2 strips attachments off
        // non-U+FFFC characters.
        let anchorParagraph = NSMutableParagraphStyle()
        anchorParagraph.lineBreakMode = .byClipping
        anchorParagraph.maximumLineHeight = drawSize.height
        anchorParagraph.minimumLineHeight = drawSize.height
        // The carrier may be a multi-UTF-16 grapheme — a no-leading-pipe table
        // whose first header cell starts with an emoji. Attach to the whole
        // composed-character sequence so a length-1 range can't split it.
        let carrierString = attributed.string as NSString
        let carrierGlyphRange = carrierString.rangeOfComposedCharacterSequence(at: carrierRange.location)
        attributed.addAttributes([
            // A headed table is frozen and edited by clicking, so the caret steps
            // over it rather than crawling its concealed pipe source.
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(
                table: content, drawSize: drawSize, cells: cells
            ),
            .foregroundColor: PlatformColor.clear,
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .paragraphStyle: anchorParagraph
        ], range: carrierGlyphRange)

        let concealStart = NSMaxRange(carrierGlyphRange)
        if concealStart < NSMaxRange(carrierRange) {
            applyTableRowConcealment(
                to: attributed,
                range: NSRange(location: concealStart, length: NSMaxRange(carrierRange) - concealStart)
            )
        }
    }
}

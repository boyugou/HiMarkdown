import MarkdownCore
import PlatformKit

/// Per-row style application for table rows (header, separator, data) and the
/// grid-attachment installer, split out of `MarkdownAttributeRenderer+TableGrid.swift`
/// to keep that file under its line-count ceiling (see `OpenSourceReadinessTests`).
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
        // Breathing room ABOVE the grid so it doesn't butt against the block
        // above it. Trailing space is deliberately NOT put here: paragraph
        // spacing after the carrier line is part of that line, so a click in the
        // band below the image maps back to a table row and wrongly reverts the
        // grid to source. Below-spacing is provided by the following block's
        // leading spacing instead (the blank after a table is kept visible).
        anchorParagraph.paragraphSpacingBefore = 12 * CGFloat(settings.bodyFontSize) / 17.0
        // The carrier may be a multi-UTF-16 grapheme — a no-leading-pipe table
        // whose first header cell starts with an emoji. Attach to the whole
        // composed-character sequence so a length-1 range can't split it.
        let carrierString = attributed.string as NSString
        // Inset the grid to match a leading-whitespace-indented table's source
        // column — e.g. a table written under a list item (`  | a | b |`) parses
        // as a sibling top-level table, and without this the grid jumps to the
        // left margin while the source sat indented. The block-image drawers on
        // both platforms offset their left edge by `firstLineHeadIndent`. A
        // non-indented table measures "" -> zero, so the common case is unchanged.
        let indent = tableCarrierLeadingIndent(in: carrierString, at: carrierRange.location)
        anchorParagraph.firstLineHeadIndent = indent
        anchorParagraph.headIndent = indent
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

    /// The point width of the run of spaces/tabs starting at `location` measured
    /// in the body font, so an indented table's grid lands where its source pipe
    /// column sat. Tabs are measured at the body font's natural advance.
    private func tableCarrierLeadingIndent(in source: NSString, at location: Int) -> CGFloat {
        var end = location
        while end < source.length {
            let c = source.character(at: end)
            guard c == 0x20 || c == 0x09 else { break }
            end += 1
        }
        guard end > location else { return 0 }
        let whitespace = source.substring(with: NSRange(location: location, length: end - location))
        let font = bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .regular)
        return (whitespace as NSString).size(withAttributes: [.font: font]).width
    }
}

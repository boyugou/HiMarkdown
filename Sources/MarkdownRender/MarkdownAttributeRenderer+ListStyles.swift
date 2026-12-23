import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Number of enclosing list items that contain this marker's column.
    func listDepth(for block: MarkdownBlock, source: String) -> Int {
        MarkdownListIndent.depth(of: block.markupRange, in: source as NSString)
    }

    /// Shared first-line indent for every list kind — unordered, ordered, task —
    /// and definition descriptions, so interleaved list kinds share one left
    /// edge (an ordered item's number aligns with a bullet above or below it).
    /// Nesting steps in from here via `listIndent`.
    var listBaseIndent: CGFloat { 24 }

    /// Per-level indent step for a nested list item, shared with the quoted/
    /// callout list styling (`applyQuotedListDepthIndent`) so a nested item
    /// steps in by the same visual amount whether it sits at the top level or
    /// inside a blockquote/callout.
    static let listIndentStep: CGFloat = 28

    /// Paragraph indent for a list item: the single-level `base` plus one
    /// `step` per nesting level, so nested items visually step in and wrapped
    /// lines align under the item text.
    func listIndent(base: CGFloat, depth: Int, step: CGFloat = MarkdownAttributeRenderer.listIndentStep) -> CGFloat {
        base + CGFloat(depth) * step
    }

    /// The full source line of a list item — the marker prefix joined with the
    /// content — so a paragraph style applied here governs the whole paragraph.
    /// (TextKit derives a paragraph's attributes from its first character, which
    /// lives in the marker prefix, not the content range.)
    func listLineParagraphRange(_ block: MarkdownBlock) -> NSRange {
        guard let markup = block.markupRange,
              markup.location != NSNotFound, markup.length > 0,
              block.contentRange.location != NSNotFound else {
            return block.contentRange
        }
        let start = min(markup.location, block.contentRange.location)
        // The text of an item that starts with a code fence is not part of its content.
        let end = max(NSMaxRange(markup), NSMaxRange(block.contentRange), NSMaxRange(block.sourceRange))
        return NSRange(location: start, length: max(0, end - start))
    }

    /// Width reserved for a drawn bullet glyph on the marker character (see
    /// `applyBulletAttachment`). Exposed so the list paragraph style can hang
    /// wrapped lines by exactly this amount, aligning them under the item text.
    var bulletBoxWidth: CGFloat { CGFloat(settings.bodyFontSize) * 1.25 }

    /// Marker-column width a task checkbox glyph reserves (matches the box width
    /// in `applyTaskCheckbox`), so a task item hangs its wrapped lines
    /// under the text just like a bullet item.
    var checkboxBoxWidth: CGFloat { CGFloat(settings.bodyFontSize) * 1.5 }

    /// - Parameter hangingExtra: amount added to `headIndent` beyond
    ///   `firstLineHeadIndent`, so a wrapped continuation line aligns under the
    ///   item's text rather than sliding back under its marker. Pass the marker
    ///   column width (e.g. `bulletBoxWidth`); 0 keeps a flat indent.
    /// Visual gap rendered after each list item. The source stays a tight list
    /// (single `\n` between items, no blank line that would make it a loose list
    /// on export); the breathing room between items is presentation-only, scaled
    /// to the body size.
    var listItemParagraphSpacing: CGFloat { CGFloat(settings.bodyFontSize) * 0.7 }

    func listParagraphStyle(indent: CGFloat, hangingExtra: CGFloat = 0) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = indent + max(0, hangingExtra)
        paragraph.paragraphSpacing = listItemParagraphSpacing
        return paragraph
    }

    /// Extra space kerned onto an ordered marker's trailing space so the number
    /// is not crowded against its content. Shared between the marker's rendered
    /// kern and the column-width math so the two agree.
    var orderedMarkerTrailingKern: CGFloat { CGFloat(settings.bodyFontSize) * 0.42 }

    /// Tabular (monospaced) figures at the body size for ordered-list numbers, so
    /// `1.`/`2.`/`3.` measure identically and their left edges align under the
    /// right-aligned column. The body font's proportional figures draw `1`
    /// narrower than `2`/`3`, which shifted each number's left edge. Both the
    /// rendered marker (see the `.orderedListItem` style) and the column math
    /// below use this font so the two agree.
    func orderedMarkerFont() -> PlatformFont {
        PlatformFont.monospacedDigitSystemFont(ofSize: CGFloat(settings.bodyFontSize), weight: .regular)
    }

    func applyOrderedListMarkerStyle(in attributed: NSMutableAttributedString, range: NSRange) {
        guard range.length >= 3, NSMaxRange(range) <= attributed.length else { return }
        attributed.addAttribute(.font, value: orderedMarkerFont(), range: range)
        attributed.addAttribute(
            .kern,
            value: orderedMarkerTrailingKern,
            range: NSRange(location: NSMaxRange(range) - 1, length: 1)
        )
        // Remember the rendered delimiter so deleting its space can restore
        // the prose layout during the edit that removes the commitment.
        attributed.addAttribute(
            .hiMarkdownOrderedListDelimiter,
            value: true,
            range: NSRange(location: NSMaxRange(range) - 2, length: 1)
        )
    }

    /// Rendered width of an ordered-list marker string (`"12. "`) in the
    /// tabular-figures marker font, including the trailing-space kern.
    func orderedMarkerWidth(_ marker: String) -> CGFloat {
        let glyphs = (marker as NSString).size(withAttributes: [.font: orderedMarkerFont()]).width
        return glyphs + orderedMarkerTrailingKern
    }

    /// Fixed width reserved for the ordered-list number column, sized for a
    /// two-digit marker. Content (and wrapped lines) begin at `base + column`, so
    /// the items of a list left-align regardless of digit count; a marker wider
    /// than the column (100+) simply starts a little further left while its
    /// content stays aligned.
    func orderedMarkerColumnWidth() -> CGFloat {
        orderedMarkerWidth("00. ")
    }

    /// The full rendered marker text of an ordered-list item, including any
    /// leading nesting indentation (`"  12. "`). The whole prefix is laid out on
    /// the first line starting at `firstLineHeadIndent`, so the column math must
    /// measure all of it; subtracting the full width lands content at
    /// `base + column` (the leading-space glyphs are absorbed into the smaller
    /// `firstLineHeadIndent`), keeping nested and top-level content aligned.
    func orderedMarkerText(for block: MarkdownBlock, source: String) -> String {
        let ns = source as NSString
        guard let markup = block.markupRange,
              markup.location != NSNotFound, markup.length > 0,
              NSMaxRange(markup) <= ns.length else {
            return "0. "
        }
        return ns.substring(with: markup)
    }

    /// Paragraph style for an ordered-list item that right-aligns the number in a
    /// fixed column: the marker ends at `base + column`, so content on the first
    /// line (which flows at `firstLineHeadIndent + markerWidth`) and wrapped lines
    /// (`headIndent`) both start at `base + column`, left-aligned across the list.
    /// Right-aligned ordered-list paragraph style for `block`, resolving its
    /// nesting base indent and the rendered width of its own number marker.
    func orderedListParagraphStyle(for block: MarkdownBlock, source: String, depth: Int) -> NSParagraphStyle {
        let base = listIndent(base: listBaseIndent, depth: depth)
        let markerWidth = orderedMarkerWidth(orderedMarkerText(for: block, source: source))
        return orderedListParagraphStyle(base: base, markerWidth: markerWidth)
    }

    func orderedListParagraphStyle(base: CGFloat, markerWidth: CGFloat, hangingExtra: CGFloat = 0) -> NSParagraphStyle {
        let column = orderedMarkerColumnWidth()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        paragraph.headIndent = base + column + hangingExtra
        paragraph.firstLineHeadIndent = max(0, base + column - markerWidth)
        paragraph.paragraphSpacing = listItemParagraphSpacing
        return paragraph
    }
}

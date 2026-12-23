import MarkdownCore
import PlatformKit

/// The geometry of lists. The text of all items of a level starts in one column, and the marker
/// stands to its left, right-aligned to it: a bullet, a checkbox or a number of any length.
public extension MarkdownAttributeRenderer {
    var metrics: MarkdownPageMetrics { MarkdownPageMetrics(bodySize: CGFloat(settings.bodyFontSize)) }

    /// Number of enclosing list items that contain this marker's column.
    func listDepth(for block: MarkdownBlock, source: String) -> Int {
        MarkdownListIndent.depth(of: block.markupRange, in: source as NSString)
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

    /// Text that starts at `textIndent` on every line. The first line begins `markerWidth` before
    /// it, with a marker or with the spaces that indent the line in the source.
    func indentedParagraphStyle(textIndent: CGFloat, markerWidth: CGFloat = 0) -> NSParagraphStyle {
        let paragraph = bodyParagraphStyle()
        paragraph.headIndent = textIndent
        paragraph.firstLineHeadIndent = max(0, textIndent - markerWidth)
        return paragraph
    }

    /// Tabular (monospaced) figures at the body size for ordered-list numbers, so
    /// the numbers of a list stand exactly under each other. The rendered marker
    /// and the width that is measured for it use the same font.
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

    /// What the space behind a number lacks to the gap that every marker keeps.
    private var orderedMarkerTrailingKern: CGFloat {
        metrics.listMarkerGap - (" " as NSString).size(withAttributes: [.font: orderedMarkerFont()]).width
    }

    /// Rendered width of an ordered-list marker with its gap (`"12. "`), including
    /// the spaces that indent a nested item in the source.
    func orderedMarkerWidth(_ marker: String) -> CGFloat {
        let glyphs = (marker as NSString).size(withAttributes: [.font: orderedMarkerFont()]).width
        return glyphs + orderedMarkerTrailingKern
    }
}

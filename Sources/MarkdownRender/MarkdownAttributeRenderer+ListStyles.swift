import MarkdownCore
import PlatformKit

/// The geometry of lists. The text of all items of a level starts in one column, and the marker
/// stands to its left, right-aligned to it: a bullet, a checkbox or a number of any length.
public extension MarkdownAttributeRenderer {
    var metrics: MarkdownPageMetrics {
        MarkdownPageMetrics(bodySize: CGFloat(settings.bodyFontSize), columnWidth: columnWidth)
    }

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

    /// Text that starts at `textIndent` on every line. The first line begins before it, with the
    /// spaces that indent the line in the source and with a marker of the width `markerWidth`.
    internal func indentedParagraphStyle(
        textIndent: CGFloat, markerWidth: CGFloat = 0, prefix: LeadingSpace? = nil
    ) -> NSParagraphStyle {
        let paragraph = bodyParagraphStyle()
        paragraph.headIndent = min(metrics.maximumTextIndent, textIndent)
        paragraph.firstLineHeadIndent = max(0, paragraph.headIndent - markerWidth - (prefix?.width ?? 0))
        if let prefix, !prefix.tabEnds.isEmpty {
            // A tab goes to the next stop, and the usual stops do not know where this line starts.
            let stops = prefix.tabEnds.map {
                NSTextTab(textAlignment: .left, location: paragraph.firstLineHeadIndent + $0)
            }
            let last = stops.last?.location ?? 0
            paragraph.tabStops = stops + paragraph.tabStops.filter { $0.location > last + 1 }
        }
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

    /// The style of a numbered item whose text starts at `textIndent`.
    ///
    /// - Parameters:
    ///   - marker: The number with its delimiter, the space behind it, and the spaces that indent
    ///     a nested item in the source.
    ///   - extraWidth: The room of a checkbox behind the number.
    internal func orderedItemParagraphStyle(
        textIndent: CGFloat, marker: NSRange, source: NSString, extraWidth: CGFloat = 0
    ) -> NSParagraphStyle {
        let font = orderedMarkerFont()
        let spaces = MarkdownListMarkerGeometry.leadingIndent(in: source, line: marker).length
        let number = NSRange(location: marker.location + spaces, length: marker.length - spaces)
        let glyphs = (source.substring(with: number) as NSString).size(withAttributes: [.font: font]).width
        return indentedParagraphStyle(
            textIndent: textIndent + extraWidth, markerWidth: glyphs + orderedMarkerTrailingKern + extraWidth,
            prefix: LeadingSpace(
                in: source, range: NSRange(location: marker.location, length: spaces), font: font
            )
        )
    }

    /// The spaces in front of a drawn marker. They are hidden and take no room, and a tab among
    /// them must not take any either.
    internal func hiddenPrefix(of marker: NSRange?, source: NSString) -> LeadingSpace? {
        guard let marker else { return nil }
        let length = MarkdownListMarkerGeometry.leadingIndent(in: source, line: marker).length
        return LeadingSpace(
            in: source, range: NSRange(location: marker.location, length: length),
            font: MarkdownAttributeRenderer.concealedMarkupFont
        )
    }
}

/// The spaces and tabs in front of a line, with a tab as wide as the spaces up to the next column
/// that is a multiple of four.
struct LeadingSpace {
    let width: CGFloat
    /// Where each tab ends, measured from the start of the line.
    let tabEnds: [CGFloat]

    init(in source: NSString, range: NSRange, font: PlatformFont) {
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        var column = 0
        var ends: [CGFloat] = []
        for index in range.location..<NSMaxRange(range) {
            guard source.character(at: index) == 0x09 else {
                column += 1
                continue
            }
            column += 4 - column % 4
            ends.append(CGFloat(column) * space)
        }
        width = CGFloat(column) * space
        tabEnds = ends
    }
}

import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Spacing of a rendered table-of-contents row, in points (scales with body).
    private var tocRowHeight: CGFloat { CGFloat(settings.bodyFontSize) * 1.55 }
    private var tocVerticalPadding: CGFloat { CGFloat(settings.bodyFontSize) * 0.6 }
    private var tocIndentPerLevel: CGFloat { 16 }

    /// Renders a `[toc]` directive in place as a clickable nested heading list. The
    /// `[toc]` source is concealed and its carrier character reserves the list's
    /// height; `MarkdownTextView.drawTableOfContents` paints the rows and a click
    /// on a row scrolls to its heading. With no headings (or a degenerate line) it
    /// falls back to the plain accent directive styling.
    func applyTableOfContents(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        document: ParsedMarkdown,
        width: CGFloat
    ) {
        let lineRange = block.sourceRange
        guard lineRange.length > 0, NSMaxRange(lineRange) <= attributed.length else { return }
        let entries = tableOfContentsEntries(in: document)
        guard !entries.isEmpty else {
            attributed.addAttributes([
                .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .medium),
                .foregroundColor: settings.palette.color(.accent),
                .backgroundColor: settings.palette.color(.codeBackground).withAlphaComponent(0.55)
            ], range: lineRange)
            return
        }

        attributed.addAttribute(.hiMarkdownGeneratedBlockLine, value: true, range: lineRange)
        let listHeight = tocRowHeight * CGFloat(entries.count) + tocVerticalPadding * 2
        let drawWidth = width > 0 ? width : 600
        let glyph = MarkdownTableOfContentsGlyph(
            entries: entries,
            drawSize: CGSize(width: drawWidth, height: listHeight),
            rowHeight: tocRowHeight,
            indentPerLevel: tocIndentPerLevel
        )

        let anchor = NSMutableParagraphStyle()
        anchor.lineBreakMode = .byClipping
        anchor.maximumLineHeight = listHeight
        anchor.minimumLineHeight = listHeight
        anchor.paragraphSpacingBefore = CGFloat(settings.bodyFontSize) * 0.4
        attributed.addAttributes([
            .hiMarkdownTableOfContents: glyph,
            .foregroundColor: PlatformColor.clear,
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .paragraphStyle: anchor
        ], range: NSRange(location: lineRange.location, length: 1))

        if lineRange.length > 1 {
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 0.1)
            ], range: NSRange(location: lineRange.location + 1, length: lineRange.length - 1))
        }
    }
}

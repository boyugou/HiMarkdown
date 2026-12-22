import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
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
        let glyph = MarkdownTableOfContentsGlyph(
            entries: entries, width: width > 0 ? width : 600, bodySize: CGFloat(settings.bodyFontSize)
        )
        let listHeight = glyph.drawSize.height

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

import MarkdownCore
import PlatformKit

/// A note has a number, raised in the text and beside the note. The labels of the source show while
/// the caret is in them, and where there is no number: for a reference without a note and for a note
/// without a reference.
extension MarkdownAttributeRenderer {
    /// Where the text of a note starts, on every line.
    private var noteIndent: CGFloat { metrics.listLevelIndent }
    private var noteFont: PlatformFont { bodyFont(ofSize: CGFloat(settings.bodyFontSize - 2)) }

    func applyFootnoteNumberIfNeeded(
        to attributed: NSMutableAttributedString, reference span: MarkdownSpan, visibility: MarkupVisibility,
        numbers: @autoclosure () -> MarkdownFootnoteNumbers
    ) {
        guard case .footnoteReference(let label) = span.kind, visibility == .concealed,
              let number = numbers()[label] else { return }
        let text = footnoteNumber(number, besideTextOfSize: CGFloat(settings.bodyFontSize))
        let size = text.size()
        // The label is raised, too. Its place would count twice.
        attributed.removeAttribute(.baselineOffset, range: span.sourceRange)
        applyInlineImageGlyph(
            to: attributed, sourceRange: span.sourceRange, artwork: .text(text),
            drawSize: CGSize(width: ceil(size.width), height: ceil(size.height)),
            baselineOffset: footnoteNumberDepth(besideTextOfSize: CGFloat(settings.bodyFontSize)),
            // Without it, the notes 1 and 2 of one word would read as 12.
            trailingGap: isFollowedByFootnoteReference(span, in: attributed.string as NSString) ? 4 : nil
        )
    }

    /// A note is a step smaller than the text. All of its lines start in one column, to the right
    /// of the number.
    func applyFootnoteStyle(
        to attributed: NSMutableAttributedString, note block: MarkdownBlock, source: NSString,
        visibilityPolicy: MarkupVisibilityPolicy, numbers: @autoclosure () -> MarkdownFootnoteNumbers
    ) {
        attributed.addAttributes([
            .font: noteFont,
            .foregroundColor: metadataBlockTextColor,
            .paragraphStyle: indentedParagraphStyle(textIndent: noteIndent, markerWidth: noteIndent)
        ], range: block.sourceRange)
        guard let marker = noteMarker(of: block, in: source), !visibilityPolicy.isRangeActive(marker),
              let number = numbers().number(of: block, in: source) else {
            styleSubtleSourceMarkup(in: attributed, range: block.markupRange)
            return
        }
        let size = noteFont.pointSize
        let text = NSMutableAttributedString(attributedString: footnoteNumber(number, besideTextOfSize: size))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        paragraph.tailIndent = -metrics.listMarkerGap
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        applyInlineImageGlyph(
            to: attributed, sourceRange: marker, artwork: .text(text),
            drawSize: CGSize(width: noteIndent, height: ceil(text.size().height)),
            baselineOffset: footnoteNumberDepth(besideTextOfSize: size), trailingGap: 0, carrierFont: noteFont
        )
    }

    /// The label of a note with the spaces behind it.
    private func noteMarker(of block: MarkdownBlock, in source: NSString) -> NSRange? {
        guard var marker = block.markupRange else { return nil }
        while NSMaxRange(marker) < NSMaxRange(block.contentRange),
              [0x20, 0x09].contains(source.character(at: NSMaxRange(marker))) { marker.length += 1 }
        return marker
    }

    /// An indented line below a note, which goes on with it.
    func applyFootnoteContinuationStyle(
        to attributed: NSMutableAttributedString, line block: MarkdownBlock, source: NSString
    ) {
        let spaces = NSRange(
            location: block.sourceRange.location,
            length: MarkdownListMarkerGeometry.leadingIndent(in: source, line: block.sourceRange).length
        )
        attributed.addAttributes([
            .font: noteFont,
            .foregroundColor: metadataBlockTextColor,
            .paragraphStyle: indentedParagraphStyle(
                textIndent: noteIndent, prefix: LeadingSpace(in: source, range: spaces, font: noteFont)
            )
        ], range: block.sourceRange)
    }

    func footnoteNumber(_ number: Int, besideTextOfSize size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: String(number), attributes: [
            .font: footnoteNumberFont(besideTextOfSize: size),
            .foregroundColor: settings.palette.color(.link)
        ])
    }

    /// From the line the text stands on to the one the number stands on. The number is
    /// then as high as a capital letter. More would make the row of a table higher.
    func footnoteNumberRise(besideTextOfSize size: CGFloat) -> CGFloat { (0.24 * size).rounded(.down) }

    private func footnoteNumberFont(besideTextOfSize size: CGFloat) -> PlatformFont {
        bodyFont(ofSize: 0.7 * size, weight: .medium)
    }

    /// From the line the text stands on to the lower edge of the raised number.
    private func footnoteNumberDepth(besideTextOfSize size: CGFloat) -> CGFloat {
        footnoteNumberRise(besideTextOfSize: size) + footnoteNumberFont(besideTextOfSize: size).descender
    }

    private func isFollowedByFootnoteReference(_ span: MarkdownSpan, in source: NSString) -> Bool {
        let next = NSMaxRange(span.sourceRange)
        return next + 1 < source.length && source.character(at: next) == 0x5B && source.character(at: next + 1) == 0x5E
    }
}

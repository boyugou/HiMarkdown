import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    func applyBulletAttachment(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        resolvedDepth: Int? = nil
    ) {
        guard let marker = blockMarkerRangeAndIndent(block: block, source: source) else {
            return
        }

        let rawDepth = resolvedDepth ?? max(0, marker.leadingWhitespace) / 2
        // Cycle the marker shape every three levels (disc/ring/square, the
        // common nested-list convention) instead of clamping to a square for all
        // deep levels, so a 4th/5th nesting level is visually distinct.
        let depth = rawDepth % 3
        // The bullet is painted by the text view over the concealed marker's
        // rect (see MarkdownTextView.drawBulletGlyphs); the literal `-`/`*`/`+`
        // stays in storage but is colored clear. NSTextAttachment cannot be
        // used — TextKit 2 strips attachments off non-U+FFFC characters.
        //
        // Reserve a fixed marker box (bullet diameter + a clear gap) on the
        // marker character via `.kern`, and collapse the trailing marker space,
        // so the body text begins a consistent distance after the bullet
        // instead of butting against it.
        let font = bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        let markerChar = (attributed.string as NSString).substring(with: marker.range)
        let natural = (markerChar as NSString).size(withAttributes: [.font: font]).width
        // Shared with listParagraphStyle's hanging indent so wrapped lines align
        // exactly under the text following the bullet.
        let boxWidth = bulletBoxWidth
        attributed.addAttributes([
            .hiMarkdownBulletGlyph: MarkdownBulletGlyph(depth: depth, color: settings.palette.color(.secondaryText)),
            .foregroundColor: PlatformColor.clear,
            .font: font,
            .kern: max(0, boxWidth - natural)
        ], range: marker.range)
        // Collapse any marker characters after the bullet (the space in `- `)
        // to zero width so they don't add a second, uncontrolled gap.
        if let markupRange = block.markupRange,
           NSMaxRange(markupRange) <= attributed.length,
           NSMaxRange(markupRange) > NSMaxRange(marker.range) {
            let restLocation = NSMaxRange(marker.range)
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .kern: 0
            ], range: NSRange(location: restLocation, length: NSMaxRange(markupRange) - restLocation))
        }
    }

    private func blockMarkerRangeAndIndent(
        block: MarkdownBlock,
        source: String
    ) -> (range: NSRange, leadingWhitespace: Int)? {
        guard let markupRange = block.markupRange,
              markupRange.location != NSNotFound,
              markupRange.length > 0 else {
            return nil
        }

        let nsSource = source as NSString
        guard markupRange.location + markupRange.length <= nsSource.length else {
            return nil
        }

        let markup = nsSource.substring(with: markupRange)
        var leadingWhitespace = 0
        for character in markup {
            if character == " " || character == "\t" {
                leadingWhitespace += 1
            } else {
                break
            }
        }

        let markerLocation = markupRange.location + leadingWhitespace
        guard markerLocation < markupRange.location + markupRange.length else {
            return nil
        }

        return (NSRange(location: markerLocation, length: 1), leadingWhitespace)
    }
}

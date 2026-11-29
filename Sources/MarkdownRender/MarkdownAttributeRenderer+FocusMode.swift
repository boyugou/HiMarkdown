import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Dims paragraphs that do not contain any active-range character by
    /// overriding their foreground color to a muted theme color. Paragraphs
    /// containing at least one active-range character are left at their
    /// normal color. When `activeRanges` is empty, no dimming is applied so
    /// the toggle is a no-op until a selection or insertion point exists.
    func applyFocusModeDimming(
        to attributed: NSMutableAttributedString,
        activeRanges: [NSRange],
        source: String,
        restrictedTo: NSRange? = nil
    ) {
        let nsSource = source as NSString
        let length = nsSource.length
        guard length > 0 else { return }

        let fullRange = NSRange(location: 0, length: length)
        let scanRange = restrictedTo.map { NSIntersectionRange($0, fullRange) } ?? fullRange
        guard scanRange.length > 0 else { return }

        var location = scanRange.location
        while location < NSMaxRange(scanRange) {
            let paragraphRange = nsSource.paragraphRange(for: NSRange(location: location, length: 0))
            let renderRange = NSIntersectionRange(paragraphRange, scanRange)
            let isActiveParagraph = MarkupVisibilityPolicy.paragraphContainsActiveRange(
                activeRanges,
                paragraph: paragraphRange,
                documentLength: length
            )
            if renderRange.length > 0, !isActiveParagraph {
                // Dim only the visible glyphs. Concealed markup and block/inline
                // image-glyph carriers are hidden with a `.clear` foreground; the
                // carrier's font is sized to reserve the image's height, so
                // recoloring it to the dimmed color would reveal a giant stray
                // glyph behind a Mermaid/math/image block. Skip transparent spans
                // so concealment survives focus dimming.
                attributed.enumerateAttribute(.foregroundColor, in: renderRange, options: []) { value, subRange, _ in
                    if let color = value as? PlatformColor, color.srgbComponents.alpha == 0 { return }
                    attributed.addAttribute(.foregroundColor, value: focusDimmedTextColor, range: subRange)
                }
            }

            let next = paragraphRange.location + paragraphRange.length
            if next <= location { break }
            location = next
        }
    }

    private var focusDimmedTextColor: PlatformColor {
        settings.palette.color(.secondaryText).withAlphaComponent(0.68)
    }
}

import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Fades the paragraphs that do not contain any active-range character
    /// toward the page. Every color keeps its hue and loses the same share of
    /// its strength, so nothing stands out more than before. Paragraphs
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
                    let color = value as? PlatformColor ?? settings.palette.color(.text)
                    guard color != .clear, color.srgbComponents.alpha > 0 else { return }
                    attributed.addAttribute(.foregroundColor, value: Self.fadedInFocusMode(color), range: subRange)
                }
                // What is drawn in place of text fades with it.
                attributed.addAttribute(.hiMarkdownFaded, value: true, range: renderRange)
            }

            let next = paragraphRange.location + paragraphRange.length
            if next <= location { break }
            location = next
        }
    }

    /// How far text outside the active paragraph moves toward the page.
    static var focusFade: CGFloat { 0.65 }

    /// Two dynamic colors are never equal, so each color has one faded version. A render that
    /// changes nothing then gives equal styles.
    internal static func fadedInFocusMode(_ color: PlatformColor) -> PlatformColor {
        if let known = fadedColors.object(forKey: color) { return known }
        let faded = color.faded(by: focusFade)
        fadedColors.setObject(faded, forKey: color)
        return faded
    }

    /// `NSCache` can be used from several threads.
    nonisolated(unsafe) private static let fadedColors: NSCache<PlatformColor, PlatformColor> = {
        let cache = NSCache<PlatformColor, PlatformColor>()
        cache.countLimit = 256
        return cache
    }()
}

public extension NSAttributedString.Key {
    /// A paragraph that focus mode has faded.
    static let hiMarkdownFaded = NSAttributedString.Key("HiMarkdownFaded")
}

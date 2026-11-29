import PlatformKit
import MarkdownCore

/// Renders a `<ruby>BASE<rt>READING</rt></ruby>` annotation as a single image:
/// the base text at body size with the smaller reading (furigana) centered
/// above it. Image-based because TextKit 2 strips attachments off non-U+FFFC
/// characters, so the editor paints this over the concealed markup via the
/// inline-image-glyph path (see `MarkdownAttributeRenderer.applyInlineImageGlyph`).
public final class MarkdownRubyAttachment {
    /// Gap between the reading and the base, and side padding, as fractions of
    /// the body point size — kept proportional so the layout scales with zoom.
    private static let verticalGapRatio: CGFloat = 0.08
    private static let horizontalPaddingRatio: CGFloat = 0.15
    /// Reading text is rendered at this fraction of the base point size.
    private static let readingScale: CGFloat = 0.5

    public let image: PlatformImage?
    /// Bitmap size in points.
    public let drawSize: CGSize
    /// Distance from the base text's baseline to the bitmap's bottom edge,
    /// stored negative to match the `NSTextAttachment.bounds.origin.y` /
    /// inline-image-glyph convention (the bitmap bottom sits this far below the
    /// surrounding text baseline, i.e. by the base font's descender).
    public let baselineOffset: CGFloat

    public init(base: String, reading: String, pointSize: CGFloat, color: PlatformColor) {
        let baseFont = PlatformFont.systemFont(ofSize: pointSize)
        let readingFont = PlatformFont.systemFont(ofSize: max(6, pointSize * Self.readingScale))
        let baseAttrs: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: color]
        let readingAttrs: [NSAttributedString.Key: Any] = [.font: readingFont, .foregroundColor: color]

        let baseString = NSAttributedString(string: base, attributes: baseAttrs)
        let readingString = NSAttributedString(string: reading, attributes: readingAttrs)
        let baseSize = baseString.size()
        let readingSize = readingString.size()

        let padding = pointSize * Self.horizontalPaddingRatio
        let gap = pointSize * Self.verticalGapRatio
        let contentWidth = max(baseSize.width, readingSize.width)
        let width = contentWidth + padding * 2
        let height = readingSize.height + gap + baseSize.height
        let size = CGSize(width: max(1, width.rounded(.up)), height: max(1, height.rounded(.up)))

        self.drawSize = size
        // The base font's descender sits below the surrounding baseline.
        self.baselineOffset = -abs(baseFont.descender)

        // The base occupies the bottom band; the reading is centered above it.
        #if canImport(AppKit)
        let rendered = NSImage(size: size)
        rendered.lockFocus()
        baseString.draw(at: CGPoint(x: (size.width - baseSize.width) / 2, y: 0))
        readingString.draw(at: CGPoint(
            x: (size.width - readingSize.width) / 2,
            y: baseSize.height + gap
        ))
        rendered.unlockFocus()
        self.image = rendered
        #else
        // PlatformGraphics gives a top-left context, so the same layout is
        // expressed with the base at the bottom band and the reading above it.
        self.image = PlatformGraphics.image(size: size) { _ in
            baseString.draw(at: CGPoint(
                x: (size.width - baseSize.width) / 2,
                y: size.height - baseSize.height
            ))
            readingString.draw(at: CGPoint(
                x: (size.width - readingSize.width) / 2,
                y: size.height - baseSize.height - gap - readingSize.height
            ))
        }
        #endif
    }
}

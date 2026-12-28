import PlatformKit

public extension NSLayoutManager {
    /// The room, in container coordinates, that the hidden character at `index` keeps for a
    /// drawing: its own width and its kerning. In right-to-left text the bounding rect of a glyph
    /// is not its place, but its location is the left edge of its room in both directions.
    func reservedSpan(forCharacterAt index: Int) -> (minX: CGFloat, width: CGFloat)? {
        guard let textStorage, index < textStorage.length else { return nil }
        let glyph = glyphIndexForCharacter(at: index)
        guard glyph < numberOfGlyphs else { return nil }
        let attributes = textStorage.attributes(at: index, effectiveRange: nil)
        guard let font = attributes[.font] as? PlatformFont else { return nil }
        let source = textStorage.string as NSString
        let character = source.substring(with: source.rangeOfComposedCharacterSequence(at: index))
        let kerning = attributes[.kern] as? CGFloat ?? 0
        return (
            lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX + location(forGlyphAt: glyph).x,
            (character as NSString).size(withAttributes: [.font: font]).width + kerning
        )
    }

    /// The left edge of a drawing `width` wide that takes the start of the room at `index`.
    func leadingX(ofDrawing width: CGFloat, forCharacterAt index: Int) -> CGFloat? {
        guard let span = reservedSpan(forCharacterAt: index), let textStorage else { return nil }
        return textStorage.lineStartsAtRight(at: index) ? span.minX + span.width - width : span.minX
    }

    /// The picture of the checkbox at `index` and its frame in container coordinates. It is centered
    /// on the body of a label in mixed case. Line spacing and descenders do not move that center.
    @MainActor
    func checkboxPlacement(
        of checkbox: MarkdownCheckboxGlyph, forCharacterAt index: Int
    ) -> (image: PlatformImage, frame: CGRect)? {
        guard let textStorage, index < textStorage.length,
              let font = textStorage.attribute(.font, at: index, effectiveRange: nil) as? PlatformFont,
              let image = MarkdownCheckboxImageCache.image(
                  isChecked: checkbox.isChecked, pointSize: font.pointSize * 0.88, color: checkbox.color
              ),
              let x = leadingX(ofDrawing: image.size.width, forCharacterAt: index) else { return nil }
        let glyph = glyphIndexForCharacter(at: index)
        let baseline = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + location(forGlyphAt: glyph).y
        let center = baseline - (font.xHeight + font.capHeight) / 4
        return (image, CGRect(origin: CGPoint(x: x, y: center - image.size.height / 2), size: image.size))
    }
}

public extension NSAttributedString {
    /// Whether the line that holds `index` starts at the right edge.
    func lineStartsAtRight(at index: Int) -> Bool {
        guard index >= 0, index < length else { return false }
        let style = attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
        return style?.baseWritingDirection == .rightToLeft
    }
}

public extension MarkdownBlockMetrics {
    /// The left edge of a mark `width` wide in a column, `offset` from the side where its lines start.
    static func leadingX(
        offset: CGFloat, width: CGFloat, left: CGFloat, right: CGFloat, startsAtRight: Bool
    ) -> CGFloat {
        startsAtRight ? right - offset - width : left + offset
    }
}

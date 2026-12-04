import AppKit

extension MarkdownTextView {
    func drawCheckboxGlyphs(in dirtyRect: NSRect) {
        guard let textStorage, let range = visibleCharacterRange(for: dirtyRect) else { return }
        textStorage.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: range) { value, markerRange, _ in
            guard let glyph = value as? MarkdownCheckboxGlyph,
                  let placement = checkboxPlacement(glyph, markerRange: markerRange) else { return }
            placement.image.draw(
                in: placement.rect,
                from: NSRect(origin: .zero, size: placement.image.size),
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: nil
            )
        }
    }

    /// Use the text baseline and x-height so extra line leading or a different
    /// body font cannot lift the checkbox away from the words it belongs to.
    func checkboxPlacement(_ glyph: MarkdownCheckboxGlyph, markerRange: NSRange) -> (image: NSImage, rect: NSRect)? {
        guard let textStorage, let layoutManager,
              let glyphRange = renderableGlyphRange(forCharacterRange: markerRange),
              let box = glyphRect(forCharacterRange: markerRange),
              let font = textStorage.attribute(.font, at: markerRange.location, effectiveRange: nil) as? NSFont,
              let image = MarkdownCheckboxImageCache.image(isChecked: glyph.isChecked, pointSize: font.pointSize * 0.88, color: glyph.color) else { return nil }
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        let baseline = textContainerOrigin.y + fragment.minY + layoutManager.location(forGlyphAt: glyphRange.location).y
        let center = baseline - font.xHeight / 2
        let rect = NSRect(x: box.minX, y: center - image.size.height / 2, width: image.size.width, height: image.size.height)
        return (image, rect)
    }
}

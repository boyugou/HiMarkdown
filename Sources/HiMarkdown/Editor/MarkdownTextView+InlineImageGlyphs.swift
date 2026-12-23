import AppKit
import MarkdownRender

extension MarkdownTextView {
    func drawInlineImageGlyphs(in dirtyRect: NSRect) {
        guard let textStorage, let layoutManager, let range = visibleCharacterRange(for: dirtyRect) else { return }
        textStorage.enumerateAttribute(.hiMarkdownInlineImageGlyph, in: range) { value, carrierRange, _ in
            guard let glyph = value as? MarkdownInlineImageGlyph,
                  let glyphRange = renderableGlyphRange(forCharacterRange: carrierRange),
                  let leading = layoutManager.leadingX(
                      ofDrawing: glyph.drawSize.width, forCharacterAt: carrierRange.location
                  ) else { return }
            let x = self.textContainerOrigin.x + leading
            // Align the image to the text baseline rather than centering it on
            // the line: tall inline math otherwise visually floats above text.
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let baselineY = self.textContainerOrigin.y + lineRect.minY + layoutManager
                .location(forGlyphAt: glyphRange.location).y
            // baselineOffset is the renderer's content descent below baseline,
            // stored negative to match NSTextAttachment bounds.origin.y.
            let y = baselineY - glyph.drawSize.height - glyph.baselineOffset
            self.withStrength(ofTextAt: carrierRange.location) {
                glyph.draw(in: NSRect(x: x, y: y, width: glyph.drawSize.width, height: glyph.drawSize.height))
            }
        }
    }
}

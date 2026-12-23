import AppKit
import MarkdownRender

extension MarkdownTextView {
    func drawCheckboxGlyphs(in dirtyRect: NSRect) {
        guard let textStorage, let range = visibleCharacterRange(for: dirtyRect) else { return }
        textStorage.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: range) { value, markerRange, _ in
            guard let glyph = value as? MarkdownCheckboxGlyph,
                  let placement = checkboxPlacement(glyph, markerRange: markerRange) else { return }
            self.withStrength(ofTextAt: markerRange.location) {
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
    }

    func checkboxLocation(at point: NSPoint) -> Int? {
        let viewport = visibleRect
        let band = NSRect(x: viewport.minX, y: point.y, width: viewport.width, height: 1)
        guard viewport.contains(point), let textStorage,
              let range = visibleCharacterRange(for: band) else { return nil }
        var location: Int?
        textStorage.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: range) { value, markerRange, stop in
            guard let glyph = value as? MarkdownCheckboxGlyph,
                  let rect = checkboxTarget(glyph, markerRange: markerRange), rect.contains(point) else { return }
            location = markerRange.location
            stop.pointee = true
        }
        return location
    }

    func handleTaskCheckboxClick(at point: NSPoint) -> Bool {
        guard let location = checkboxLocation(at: point) else { return false }
        return markdownContainer?.toggleTaskListCompletion(at: location) == true
    }

    func checkboxTarget(_ glyph: MarkdownCheckboxGlyph, markerRange: NSRange) -> NSRect? {
        checkboxPlacement(glyph, markerRange: markerRange)?.rect.insetBy(dx: -2, dy: -2)
    }

    /// Center the checkbox against the visible body of a mixed-case label.
    /// Extra line spacing and font descenders do not move that center.
    func checkboxPlacement(_ glyph: MarkdownCheckboxGlyph, markerRange: NSRange) -> (image: NSImage, rect: NSRect)? {
        guard let textStorage, let layoutManager,
              let glyphRange = renderableGlyphRange(forCharacterRange: markerRange),
              let font = textStorage.attribute(.font, at: markerRange.location, effectiveRange: nil) as? NSFont,
              let image = MarkdownCheckboxImageCache.image(
                  isChecked: glyph.isChecked,
                  pointSize: font.pointSize * 0.88,
                  color: glyph.color
              ),
              let x = layoutManager.leadingX(ofDrawing: image.size.width, forCharacterAt: markerRange.location)
        else { return nil }
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        let baseline = textContainerOrigin.y + fragment.minY + layoutManager.location(forGlyphAt: glyphRange.location).y
        let mixedCaseHeight = (font.xHeight + font.capHeight) / 2
        let center = baseline - mixedCaseHeight / 2
        let rect = NSRect(
            x: textContainerOrigin.x + x,
            y: center - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        )
        return (image, rect)
    }
}

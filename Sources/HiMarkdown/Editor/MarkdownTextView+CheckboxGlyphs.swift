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

    func checkboxPlacement(_ glyph: MarkdownCheckboxGlyph, markerRange: NSRange) -> (image: NSImage, rect: NSRect)? {
        guard renderableGlyphRange(forCharacterRange: markerRange) != nil,
              let placement = layoutManager?.checkboxPlacement(of: glyph, forCharacterAt: markerRange.location)
        else { return nil }
        return (placement.image, placement.frame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y))
    }
}

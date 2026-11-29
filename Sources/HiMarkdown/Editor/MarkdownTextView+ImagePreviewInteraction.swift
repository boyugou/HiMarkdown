import AppKit

extension MarkdownTextView {
    /// The rendered image preview whose drawn rect contains `point` (in view
    /// coordinates), or `nil` when the point is not over an image. The draw rect
    /// is computed the same way `drawImagePreviews` paints it, so hit-testing and
    /// drawing stay in agreement.
    func imagePreview(at point: NSPoint) -> MarkdownImagePreview? {
        guard let textStorage, let layoutManager, let textContainer, textStorage.length > 0 else {
            return nil
        }
        let hitRect = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        guard let range = visibleCharacterRange(for: hitRect) else { return nil }
        var hit: MarkdownImagePreview?
        textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: range) { value, range, stop in
            guard let preview = value as? MarkdownImagePreview,
                  let glyphRange = self.renderableGlyphRange(forCharacterRange: range) else { return }
            let containerOrigin = self.textContainerOrigin
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += containerOrigin.x + preview.bounds.origin.x
            rect.origin.y += containerOrigin.y + preview.bounds.origin.y
            rect.size = preview.bounds.size
            if rect.contains(point) {
                hit = preview
                stop.pointee = true
            }
        }
        return hit
    }
}

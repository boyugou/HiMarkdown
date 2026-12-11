import AppKit

extension MarkdownTextView {
    /// The rendered image preview whose drawn rect contains `point` (in view
    /// coordinates), or `nil` when the point is not over an image. The draw rect
    /// is computed the same way `drawImagePreviews` paints it, so hit-testing and
    /// drawing stay in agreement.
    func imagePreview(at point: NSPoint) -> MarkdownImagePreview? {
        guard let textStorage, let textContainer else { return nil }
        // Include the carrier glyph even when the point is over the far edge
        // of a wide preview. Restrict discovery to the row under the mouse.
        let hitRect = NSRect(x: textContainerOrigin.x, y: point.y, width: textContainer.size.width, height: 1)
        guard let range = visibleCharacterRange(for: hitRect) else { return nil }
        var hit: MarkdownImagePreview?
        textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: range) { value, range, stop in
            guard let preview = value as? MarkdownImagePreview,
                  let rect = imagePreviewDrawRect(preview, carrierRange: range) else { return }
            if rect.contains(point) {
                hit = preview
                stop.pointee = true
            }
        }
        return hit
    }
}

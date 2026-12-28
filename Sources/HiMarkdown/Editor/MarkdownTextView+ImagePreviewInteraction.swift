import AppKit

extension MarkdownTextView {
    /// The rendered image preview whose drawn rect contains `point` (in view
    /// coordinates), or `nil` when the point is not over an image. The draw rect
    /// is computed the same way `drawImagePreviews` paints it, so hit-testing and
    /// drawing stay in agreement.
    func imagePreview(at point: NSPoint) -> MarkdownImagePreview? { hitPreview(at: point)?.preview }

    /// Opens the folder that a missing picture needs, or puts the caret at the
    /// end of its address: that shows the source, at the part that is most
    /// likely wrong.
    func handleMissingPictureClick(at point: NSPoint) -> Bool {
        guard let hit = hitPreview(at: point), let missing = hit.preview.missingPicture else { return false }
        if missing.reason == .needsFolderAccess, let openFolder = markdownContainer?.localImages.openFolder,
           let folder = textStorage?.attribute(
               .hiMarkdownImageNeedsFolderAccess, at: hit.carrier, effectiveRange: nil
           ) as? URL {
            openFolder(folder)
            return true
        }
        window?.makeFirstResponder(self)
        let address = min(hit.carrier + hit.preview.distanceToAddress, string.utf16.count)
        setSelectedRange(NSRange(location: address, length: 0))
        return true
    }

    private func hitPreview(at point: NSPoint) -> (preview: MarkdownImagePreview, carrier: Int)? {
        guard let textStorage, let textContainer else { return nil }
        // Include the carrier glyph even when the point is over the far edge
        // of a wide preview. Restrict discovery to the row under the mouse.
        let hitRect = NSRect(x: textContainerOrigin.x, y: point.y, width: textContainer.size.width, height: 1)
        guard let range = visibleCharacterRange(for: hitRect) else { return nil }
        var hit: (MarkdownImagePreview, Int)?
        textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: range) { value, range, stop in
            guard let preview = value as? MarkdownImagePreview,
                  let rect = imagePreviewDrawRect(preview, carrierRange: range) else { return }
            if rect.contains(point) {
                hit = (preview, range.location)
                stop.pointee = true
            }
        }
        return hit
    }
}

import AppKit

extension MarkdownTextView {
    var editorCanvasBackgroundColor: NSColor {
        markdownContainer?.renderSettings.palette.color(.background) ?? .textBackgroundColor
    }

    func drawEditorCanvasBackground(in dirtyRect: NSRect) {
        editorCanvasBackgroundColor.setFill()
        dirtyRect.fill()
    }

    var placeholderDrawingColor: NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else {
            return NSColor.placeholderTextColor
        }
        return palette.color(.secondaryText).withAlphaComponent(0.72)
    }

    func drawPlaceholderIfNeeded() {
        guard string.isEmpty,
              let placeholderText else {
            return
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: typingAttributes[.font] ?? NSFont.systemFont(ofSize: 17),
            .foregroundColor: placeholderDrawingColor
        ]
        let style = typingAttributes[.paragraphStyle] as? NSParagraphStyle
        let origin = NSPoint(
            x: textContainerOrigin.x + (style?.firstLineHeadIndent ?? 0),
            y: textContainerOrigin.y + 1
        )
        placeholderText.draw(at: origin, withAttributes: attributes)
    }

    func drawImagePreviews(in dirtyRect: NSRect) {
        guard let textStorage, let visibleCharacterRange = imagePreviewCharacterRange(for: dirtyRect) else { return }

        textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: visibleCharacterRange) { value, range, _ in
            guard let preview = value as? MarkdownImagePreview,
                  let drawingRect = imagePreviewDrawRect(preview, carrierRange: range) else { return }

            self.withStrength(ofTextAt: range.location) {
                preview.image.draw(
                    in: drawingRect,
                    from: NSRect(origin: .zero, size: preview.image.size),
                    operation: .sourceOver,
                    fraction: 1,
                    respectFlipped: true,
                    hints: nil
                )
            }
        }
    }

    func imagePreviewDrawRect(_ preview: MarkdownImagePreview, carrierRange: NSRange) -> NSRect? {
        guard let layoutManager,
              let glyphRange = renderableGlyphRange(forCharacterRange: carrierRange) else { return nil }
        // Center within the reserved line fragment. A hidden carrier's own
        // glyph bounds can extend above the image into the preceding paragraph.
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        let glyph = layoutManager.location(forGlyphAt: glyphRange.location)
        let origin = textContainerOrigin
        return NSRect(
            x: line.minX + glyph.x + origin.x + preview.bounds.minX,
            y: line.minY + origin.y + max(0, (line.height - preview.bounds.height) / 2),
            width: preview.bounds.width,
            height: preview.bounds.height
        )
    }

    func imagePreviewCharacterRange(for dirtyRect: NSRect) -> NSRange? {
        visibleCharacterRange(for: dirtyRect)
    }

    func renderableGlyphRange(forCharacterRange range: NSRange) -> NSRange? {
        guard let textStorage,
              let layoutManager,
              range.location != NSNotFound,
              range.location >= 0,
              range.length > 0,
              range.location < textStorage.length else {
            return nil
        }

        let clampedLength = min(range.length, textStorage.length - range.location)
        guard clampedLength > 0 else {
            return nil
        }

        let clampedRange = NSRange(location: range.location, length: clampedLength)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: clampedRange, actualCharacterRange: nil)
        guard glyphRange.location != NSNotFound, glyphRange.length > 0 else {
            return nil
        }

        return glyphRange
    }
}

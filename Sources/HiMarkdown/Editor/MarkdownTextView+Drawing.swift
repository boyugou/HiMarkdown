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

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.2
        let attributes: [NSAttributedString.Key: Any] = [
            // Track the editor's typing font size so the placeholder matches the
            // body text at any zoom level rather than a fixed 17pt.
            .font: NSFont.systemFont(ofSize: font?.pointSize ?? 17),
            .foregroundColor: placeholderDrawingColor,
            .paragraphStyle: paragraph
        ]
        let inset = textContainerInset
        let origin = NSPoint(x: inset.width + 2, y: inset.height + 1)
        placeholderText.draw(at: origin, withAttributes: attributes)
    }

    func drawImagePreviews(in dirtyRect: NSRect) {
        guard let textStorage,
              let layoutManager,
              textContainer != nil,
              textStorage.length > 0 else {
            return
        }

        guard let visibleCharacterRange = imagePreviewCharacterRange(for: dirtyRect) else {
            return
        }

        textStorage.enumerateAttribute(.hiMarkdownImagePreview, in: visibleCharacterRange) { value, range, _ in
            guard let preview = value as? MarkdownImagePreview else {
                return
            }

            guard let glyphRange = renderableGlyphRange(forCharacterRange: range) else {
                return
            }

            let containerOrigin = textContainerOrigin
            // Anchor to the glyph's LINE FRAGMENT, not `boundingRect(forGlyphRange:)`.
            // The image's carrier glyph carries a clear font sized to the image
            // height to reserve the line; its glyph bounding box is oversized and
            // mis-anchored (it can report a negative origin), which drew the image
            // at the top of the view over the heading/preceding lines. The line
            // fragment is stable. (Mirrors `blockImageGlyphDrawRect`, fixed the
            // same way for tables/math after headings.)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let glyphLocation = layoutManager.location(forGlyphAt: glyphRange.location)
            var drawingRect = NSRect(origin: .zero, size: preview.bounds.size)
            drawingRect.origin.x = lineRect.minX + glyphLocation.x + containerOrigin.x + preview.bounds.origin.x
            // Center the image within its (image-height-tall) line fragment.
            drawingRect.origin.y = lineRect.minY + containerOrigin.y
                + max(0, (lineRect.height - preview.bounds.height) / 2)

            preview.image.draw(
                in: drawingRect,
                from: NSRect(origin: .zero, size: preview.image.size),
                operation: .sourceOver,
                fraction: 1
            )
        }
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

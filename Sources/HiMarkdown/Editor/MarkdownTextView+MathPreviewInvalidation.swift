import AppKit

extension MarkdownTextView {
    func activeMathPreviewInvalidationRect(
        forCharacterRange characterRange: NSRange,
        candidatePreviewRanges: [NSRange]? = nil
    ) -> NSRect? {
        guard let textStorage, let textContainer, textStorage.length > 0 else { return nil }
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let clamped = NSIntersectionRange(characterRange, fullRange)
        guard clamped.length > 0 else { return nil }

        let fallbackEdges = (
            left: textContainerOrigin.x + MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset,
            right: textContainerOrigin.x + textContainer.size.width - MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
        )
        var previewRect: NSRect?
        // Product partial renders pass the old/new active math block ranges so
        // selection moves dirty a non-adjacent preview without enumerating the
        // whole document. The full-range fallback keeps direct/test callers
        // correct when they do not know those candidates.
        let scanRanges = candidatePreviewRanges?.compactMap { range -> NSRange? in
            let clamped = NSIntersectionRange(range, fullRange)
            return clamped.length > 0 ? clamped : nil
        } ?? [fullRange]

        for scanRange in scanRanges {
            textStorage.enumerateAttribute(.hiMarkdownMathPreview, in: scanRange) { value, carrierRange, _ in
                guard let glyph = value as? MarkdownMathPreviewGlyph,
                      let closingFenceRect = glyphRect(forCharacterRange: carrierRange) else { return }
                let layout = activeMathPreviewInvalidationLayout(
                    forCharacterAt: carrierRange.location,
                    closingFenceRect: closingFenceRect,
                    fallback: fallbackEdges
                )
                let separatorRect = NSRect(
                    x: layout.edges.left,
                    y: layout.separatorY - 1,
                    width: max(0, layout.edges.right - layout.edges.left),
                    height: 2
                )
                let imageRect = NSRect(
                    x: max(layout.edges.left, layout.edges.left + (layout.edges.right - layout.edges.left - glyph.drawSize.width) / 2),
                    y: layout.separatorY + 10,
                    width: glyph.drawSize.width,
                    height: glyph.drawSize.height
                )
                let dirty = separatorRect
                    .union(imageRect)
                    .union(layout.panelRect ?? .null)
                previewRect = previewRect.map { $0.union(dirty) } ?? dirty
            }
        }
        return previewRect
    }

    private func activeMathPreviewInvalidationLayout(
        forCharacterAt location: Int,
        closingFenceRect: NSRect,
        fallback: (left: CGFloat, right: CGFloat)
    ) -> (edges: (left: CGFloat, right: CGFloat), separatorY: CGFloat, panelRect: NSRect?) {
        let fallbackSeparatorY = (closingFenceRect.maxY + 6).rounded() + 0.5
        guard let textStorage,
              location >= 0,
              location < textStorage.length,
              let style = textStorage.attribute(.hiMarkdownCodeBlock, at: location, effectiveRange: nil) as? MarkdownCodeBlockBackground,
              let panel = codeBlockPanels(in: closingFenceRect).first(where: { $0.style.blockOriginID == style.blockOriginID }) else {
            return (fallback, fallbackSeparatorY, nil)
        }
        return (
            MarkdownActiveMathPreviewGeometry.previewEdges(panelRect: panel.rect, fallback: fallback),
            MarkdownActiveMathPreviewGeometry.separatorY(panelRect: panel.rect, closingFenceRect: closingFenceRect),
            panel.rect
        )
    }
}

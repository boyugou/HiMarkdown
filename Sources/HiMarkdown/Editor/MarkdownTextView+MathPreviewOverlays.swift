import AppKit

extension MarkdownTextView {
    /// Paints the live math preview in the paragraph-spacing gap reserved
    /// below the closing `$$` of an active math block (the edit-above /
    /// preview-below split). A faint rule separates the editable source from the
    /// rendered result.
    var activeMathPreviewSeparatorColor: NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else {
            return NSColor.separatorColor.withAlphaComponent(activeMathPreviewSeparatorAlpha)
        }
        return palette.color(.secondaryText).withAlphaComponent(activeMathPreviewSeparatorAlpha)
    }

    private var activeMathPreviewSeparatorAlpha: CGFloat {
        if let prefersDark = markdownContainer?.renderSettings.palette.theme.prefersDarkAppearance {
            return prefersDark ? 0.18 : 0.22
        }
        let match = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return match == .darkAqua ? 0.18 : 0.22
    }

    func drawMathPreviews(in dirtyRect: NSRect) {
        guard let textStorage, let textContainer, let range = visibleCharacterRange(for: dirtyRect) else { return }
        let fallbackEdges = (
            left: textContainerOrigin.x + MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset,
            right: textContainerOrigin.x + textContainer.size.width - MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
        )
        textStorage.enumerateAttribute(.hiMarkdownMathPreview, in: range) { value, fenceRange, _ in
            guard let glyph = value as? MarkdownMathPreviewGlyph,
                  let rect = glyphRect(forCharacterRange: fenceRange) else { return }
            let layout = activeMathPreviewLayout(
                forCharacterAt: fenceRange.location,
                closingFenceRect: rect,
                fallback: fallbackEdges
            )
            drawActiveMathPreviewSeparator(y: layout.separatorY, edges: layout.edges)
            drawActiveMathPreviewImage(glyph, separatorY: layout.separatorY, edges: layout.edges)
        }
    }

    private func drawActiveMathPreviewSeparator(
        y: CGFloat,
        edges: (left: CGFloat, right: CGFloat)
    ) {
        activeMathPreviewSeparatorColor.setStroke()
        let separator = NSBezierPath()
        separator.lineWidth = 1
        separator.move(to: NSPoint(x: edges.left, y: y))
        separator.line(to: NSPoint(x: edges.right, y: y))
        separator.stroke()
    }

    private func drawActiveMathPreviewImage(
        _ glyph: MarkdownMathPreviewGlyph,
        separatorY: CGFloat,
        edges: (left: CGFloat, right: CGFloat)
    ) {
        let x = max(edges.left, edges.left + (edges.right - edges.left - glyph.drawSize.width) / 2)
        let y = separatorY + 10
        glyph.image.draw(
            in: NSRect(x: x, y: y, width: glyph.drawSize.width, height: glyph.drawSize.height),
            from: NSRect(origin: .zero, size: glyph.image.size),
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: nil
        )
    }

    private func activeMathPreviewLayout(
        forCharacterAt location: Int,
        closingFenceRect: NSRect,
        fallback: (left: CGFloat, right: CGFloat)
    ) -> (edges: (left: CGFloat, right: CGFloat), separatorY: CGFloat) {
        let fallbackSeparatorY = (closingFenceRect.maxY + 6).rounded() + 0.5
        guard let textStorage,
              location >= 0,
              location < textStorage.length,
              let style = textStorage.attribute(.hiMarkdownCodeBlock, at: location, effectiveRange: nil) as? MarkdownCodeBlockBackground,
              // Bound the panel scan to the closing fence's neighborhood (the
              // method insets by ±2000pt internally, covering the whole math
              // block) instead of `.infinite`, which would force a boundingRect
              // over every code block in the document on each preview-draw frame.
              let panel = codeBlockPanels(in: closingFenceRect).first(where: { $0.style.blockOriginID == style.blockOriginID }) else {
            return (fallback, fallbackSeparatorY)
        }
        return (
            MarkdownActiveMathPreviewGeometry.previewEdges(panelRect: panel.rect, fallback: fallback),
            MarkdownActiveMathPreviewGeometry.separatorY(panelRect: panel.rect, closingFenceRect: closingFenceRect)
        )
    }
}

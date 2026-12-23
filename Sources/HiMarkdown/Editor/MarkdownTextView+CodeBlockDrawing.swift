import AppKit
import PlatformKit

extension MarkdownTextView {
    /// Off-screen vertical margin (points) added around the dirty rect when
    /// scanning for code-block panels / line numbers, so a panel straddling the
    /// viewport fold is computed in full (no clipped rounded corner on screen)
    /// while still bounding the layout cost to the viewport, not the document.
    static let codeBlockScanMargin: CGFloat = 2000

    /// Draws one rounded, full-width panel behind each contiguous code block (a
    /// unified code surface), replacing AppKit's ragged per-glyph
    /// background. Runs of the `.hiMarkdownCodeBlock` attribute that are
    /// vertically adjacent (fence delimiters plus content) merge into one panel.
    func drawCodeBlockPanels(in dirtyRect: NSRect) {
        for panel in codeBlockPanels(in: dirtyRect) {
            guard panel.rect.intersects(dirtyRect) else { continue }
            let path = NSBezierPath(roundedRect: panel.rect, xRadius: CornerRadius.panel, yRadius: CornerRadius.panel)
            panel.style.fill.setFill()
            path.fill()
            panel.style.border.setStroke()
            path.lineWidth = 1
            path.stroke()
            drawCodeLanguageLabel(panel.style.language, color: panel.style.labelColor, in: panel.rect)
        }
    }

    /// Draws the fenced block's language as a small chrome label at the
    /// panel's bottom-right edge, outside the code text's working line.
    private func drawCodeLanguageLabel(_ language: String?, color: NSColor, in panelRect: NSRect) {
        let bodyFontSize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 17)
        guard let label = MarkdownCodeLanguageLabelLayout.labelText(for: language),
              let frame = MarkdownCodeLanguageLabelLayout
                  .frame(for: language, in: panelRect, bodyFontSize: bodyFontSize) else { return }
        label.draw(
            at: frame.origin,
            withAttributes: MarkdownCodeLanguageLabelLayout.attributes(color: color, bodyFontSize: bodyFontSize)
        )
    }

    /// The panels of the code blocks in and near `dirtyRect`.
    func codeBlockPanels(in dirtyRect: NSRect = .infinite) -> [(rect: NSRect, style: MarkdownCodeBlockBackground)] {
        if drawPassActive,
           let cached = drawPassCodeBlockPanels.first(where: { $0.rect == dirtyRect }) {
            return cached.panels
        }
        // Laying out a document full of code for each frame would be slow. The margin keeps a
        // panel whole that crosses the edge of the window.
        let scanRect = dirtyRect.isInfinite ? dirtyRect : dirtyRect.insetBy(dx: 0, dy: -Self.codeBlockScanMargin)
        guard let scanRange = visibleCharacterRange(for: scanRect) else { return [] }
        let panels = (pageDecorations?.codePanels(in: scanRange) ?? []).map { (rect: $0.rect, style: $0.style) }
        if drawPassActive {
            drawPassCodeBlockPanels.append((dirtyRect, panels))
        }
        return panels
    }

    /// Marks the full panel of any code block overlapping `characterRange` for
    /// redraw.
    ///
    /// A partial render (caret move / active-line restyle) only dirties the
    /// changed line, so AppKit redraws just that strip; the code panel behind it
    /// is then repainted clipped to the strip, leaving a faint seam at the
    /// strip's edges against the lines above and below. Repainting the whole
    /// panel as a unit removes the seam. Cheap: a code-block attribute probe over
    /// the (small) changed range gates the panel computation, so clicks outside
    /// any code block do no extra work.
    func invalidateCodeBlockPanels(intersectingCharacterRange characterRange: NSRange) {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return }
        let clamped = NSIntersectionRange(characterRange, NSRange(location: 0, length: textStorage.length))
        guard clamped.length > 0 else { return }

        var touchesCodeBlock = false
        textStorage.enumerateAttribute(.hiMarkdownCodeBlock, in: clamped) { value, _, stop in
            if value != nil {
                touchesCodeBlock = true
                stop.pointee = true
            }
        }
        guard touchesCodeBlock else { return }

        guard let glyphRange = renderableGlyphRange(forCharacterRange: clamped) else { return }
        var rangeRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rangeRect.origin.x += textContainerOrigin.x
        rangeRect.origin.y += textContainerOrigin.y

        // Only compute panels near the changed range (the margin inside
        // `codeBlockPanels(in:)` covers the whole touched panel) rather than
        // scanning every code block in the document on each keystroke.
        for panel in codeBlockPanels(in: rangeRect) where panel.rect.intersects(rangeRect.insetBy(dx: -2, dy: -4)) {
            setNeedsDisplay(panel.rect.insetBy(dx: -2, dy: -2))
        }
    }
}

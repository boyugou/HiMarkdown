import AppKit

extension MarkdownTextViewContainer {
    /// Scrolls the enclosing scroll view so the line containing the current
    /// insertion point sits approximately at the vertical center of the
    /// visible viewport. No-op when typewriter mode is disabled or when
    /// required layout state (selection, layout manager, text container,
    /// enclosing scroll view) is unavailable.
    func recenterCursorIfNeeded() {
        guard typewriterMode,
              let selectedRange = singleSelectedRange(),
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: selectedRange.location, length: 0),
            actualCharacterRange: nil
        )
        let lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let inset = textView.textContainerInset
        let lineY = lineRect.midY + inset.height
        guard let scrollView = textView.enclosingScrollView else { return }
        let visibleHeight = scrollView.contentView.bounds.height
        let targetOriginY = max(0, lineY - visibleHeight / 2)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetOriginY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Re-renders while holding the caret line at the same vertical position in
    /// the viewport. Toggling Source Code Mode swaps the entire layout (large
    /// rendered headings ⇄ uniform monospace source), so every line's offset
    /// shifts; preserving only the caret's character index would keep the caret
    /// valid but jump the viewport to an unrelated region, forcing the reader to
    /// hunt for their place. Falls back to a plain re-render when layout or
    /// scroll geometry is unavailable (e.g. headless).
    func applyRenderingPreservingViewportAnchor() {
        guard let scrollView = textView.enclosingScrollView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer,
              let selectedRange = singleSelectedRange() else {
            applyMarkdownRendering(preservingSelection: true)
            return
        }
        let anchor = NSRange(location: selectedRange.location, length: 0)
        func caretTopY() -> CGFloat {
            layoutManager.ensureLayout(forCharacterRange: anchor)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: anchor, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.y += textView.textContainerOrigin.y
            return rect.minY
        }
        let offsetInViewport = caretTopY() - scrollView.contentView.bounds.minY

        applyMarkdownRendering(preservingSelection: true)

        let viewportHeight = scrollView.contentView.bounds.height
        let maxOriginY = max(0, textView.bounds.height - viewportHeight)
        let targetOriginY = min(max(0, caretTopY() - offsetInViewport), maxOriginY)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetOriginY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}

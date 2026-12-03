import AppKit

extension MarkdownTextView {
    /// The system selection stripe covers the invisible source glyphs of a
    /// rule or contents list. Replace that stripe with a full-width highlight
    /// before painting the visible rule and links.
    func drawGeneratedBlockSelection(in dirtyRect: NSRect) {
        let selection = selectedRange()
        guard selection.length > 0,
              hasGeneratedBlockLine(at: selection.location),
              renderedBlockRange(at: selection.location) == selection,
              let tint = selectedTextAttributes[.backgroundColor] as? NSColor,
              let layoutManager, let glyphs = renderableGlyphRange(forCharacterRange: selection) else { return }
        var rect = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        rect = rect.intersection(dirtyRect)
        guard !rect.isEmpty else { return }
        editorCanvasBackgroundColor.setFill()
        rect.fill()
        tint.setFill()
        rect.fill(using: .sourceOver)
    }

    /// Tints a block-image construct (table/mermaid/block-math) with the selection
    /// color when selected, called after `drawBlockImageGlyphs` so it sits over the
    /// image. AppKit fills the tall carrier line full-width behind the image, so
    /// without this the image reads as un-selected with a band beside it; the tint
    /// makes the whole block one uniformly selected rectangle.
    func drawBlockImageSelectionTint(in dirtyRect: NSRect) {
        let selection = selectedRange()
        guard selection.length > 0,
              let tint = selectedTextAttributes[.backgroundColor] as? NSColor else { return }
        tint.setFill()
        for entry in blockImageGlyphDrawRects(in: dirtyRect)
        where NSIntersectionRange(selection, entry.carrierRange).length > 0 {
            entry.rect.fill(using: .sourceOver)
        }
    }
}

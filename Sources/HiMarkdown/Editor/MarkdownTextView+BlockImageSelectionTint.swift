import AppKit

extension MarkdownTextView {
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

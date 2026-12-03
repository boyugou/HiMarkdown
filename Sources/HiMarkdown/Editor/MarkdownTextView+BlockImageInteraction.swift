import AppKit

extension MarkdownTextView {
    /// A concealed block image (table grid, Mermaid/math diagram) is a single
    /// carrier glyph; a click on it enters the block by seeding a caret at the
    /// carrier. The REVEALED source of an active block is ordinary text, so its
    /// clicks (caret placement, drag-selection) go through the standard
    /// `NSTextView` path rather than a custom handler — intercepting them broke
    /// drag-select and click-to-reposition inside an open math/table block.
    func handleBlockImageGlyphClick(at point: NSPoint) -> Bool {
        guard let carrierRange = blockImageGlyphCarrierRange(containing: point) else { return false }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: carrierRange.location, length: 0))
        return true
    }
}

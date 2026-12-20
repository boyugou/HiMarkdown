import AppKit

extension MarkdownTextView {
    private var focusedSelectionTint: NSColor? {
        guard let window, window.isKeyWindow, window.firstResponder === self else { return nil }
        return selectedTextAttributes[.backgroundColor] as? NSColor
    }

    /// The system selection stripe covers the invisible source glyphs of a
    /// rule or contents list. Replace that stripe with a full-width highlight
    /// before painting the visible rule and links.
    func drawGeneratedBlockSelection(in dirtyRect: NSRect) {
        let selections = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !selections.isEmpty,
              let textStorage, let layoutManager, let visible = visibleCharacterRange(for: dirtyRect) else { return }
        let tint = focusedSelectionTint ?? .unemphasizedSelectedTextBackgroundColor
        let source = textStorage.string as NSString
        for selection in selections {
            let scan = NSIntersectionRange(selection, visible)
            guard scan.length > 0 else { continue }
            textStorage.enumerateAttribute(.hiMarkdownGeneratedBlockLine, in: scan) { value, run, _ in
                guard value != nil else { return }
                var cursor = run.location
                while cursor < NSMaxRange(run) {
                    let line = source.lineRange(for: NSRange(location: cursor, length: 0))
                    cursor = NSMaxRange(line)
                    let block = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
                    guard NSIntersectionRange(selection, block) == block,
                          let glyphs = renderableGlyphRange(forCharacterRange: NSRange(
                              location: line.location,
                              length: 1
                          )) else { continue }
                    let rect = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
                        .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).intersection(dirtyRect)
                    guard !rect.isEmpty else { continue }
                    editorCanvasBackgroundColor.setFill()
                    rect.fill()
                    tint.setFill()
                    rect.fill(using: .sourceOver)
                }
            }
        }
    }

    /// Tints a block-image construct (table/mermaid/block-math) with the selection
    /// color when selected, called after `drawBlockImageGlyphs` so it sits over the
    /// image. AppKit fills the tall carrier line full-width behind the image, so
    /// without this the image reads as un-selected with a band beside it; the tint
    /// makes the whole block one uniformly selected rectangle.
    func drawBlockImageSelectionTint(in dirtyRect: NSRect) {
        let selections = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !selections.isEmpty else { return }
        // Let the existing grid text show through the inactive selection.
        let tint = focusedSelectionTint ?? NSColor.labelColor.withAlphaComponent(0.13)
        tint.setFill()
        for entry in blockImageGlyphDrawRects(in: dirtyRect) {
            if let table = frozenTableBlock(containing: entry.carrierRange.location) {
                if selections.contains(where: { NSIntersectionRange($0, table) == table }) {
                    entry.rect.fill(using: .sourceOver)
                }
            } else if selections.contains(where: { NSIntersectionRange($0, entry.carrierRange).length > 0 }) {
                entry.rect.fill(using: .sourceOver)
            }
        }
    }
}

import AppKit

extension MarkdownTextView {
    /// Draws the insertion point, clamped to a normal text height when the caret
    /// sits on a block-image carrier line.
    ///
    /// The layout delegate supplies native caret geometry for presented
    /// blocks. Also bound a legacy draw request on a block-image carrier.
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn: Bool) {
        super.drawInsertionPoint(in: clampedInsertionPointRect(rect), color: color, turnedOn: turnedOn)
    }

    private func clampedInsertionPointRect(_ rect: NSRect) -> NSRect {
        guard let textStorage, selectedRange().length == 0 else { return rect }
        let location = selectedRange().location
        // Check the carrier at the caret AND just behind it: a caret at the
        // carrier's trailing edge (End key, or a margin click at the block's
        // bottom) sits at NSMaxRange(carrier), where the glyph attribute is on
        // the preceding character.
        func carriesBlockImage(at index: Int) -> Bool {
            index >= 0 && index < textStorage.length
                && textStorage.attribute(.hiMarkdownBlockImageGlyph, at: index, effectiveRange: nil) != nil
        }
        guard carriesBlockImage(at: location) || carriesBlockImage(at: location - 1) else {
            return rect
        }
        let lineHeight = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 15) * 1.3
        guard rect.height > lineHeight * 1.5 else { return rect }
        var clamped = rect
        clamped.size.height = lineHeight
        return clamped
    }
}

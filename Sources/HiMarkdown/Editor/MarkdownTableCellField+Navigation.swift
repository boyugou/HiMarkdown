import AppKit

extension MarkdownTableCellField {
    /// Wrapped cell text keeps native vertical caret movement. Only the first
    /// and last visual lines hand the arrow to table-row navigation; a selection
    /// keeps the text view's native collapse behavior.
    func canMoveVerticallyWithinCell(_ editor: NSTextView, forward: Bool) -> Bool {
        let selection = editor.selectedRange()
        guard selection.length == 0 else { return true }
        let length = editor.textStorage?.length ?? 0
        guard length > 0, selection.location != NSNotFound,
              let manager = editor.layoutManager, let container = editor.textContainer else { return false }
        manager.ensureLayout(for: container)
        let caret = min(selection.location, length)
        // A trailing newline has an insertion line without a glyph. At a soft
        // wrap, affinity identifies which side of the shared offset owns it.
        if caret == length, manager.extraLineFragmentTextContainer === container {
            return !forward
        }
        let probe = caret > 0 && (caret == length || editor.selectionAffinity == .upstream) ? caret - 1 : caret
        let glyph = manager.glyphIndexForCharacter(at: min(probe, length - 1))
        var line = NSRange()
        _ = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        if forward {
            return NSMaxRange(line) < manager.numberOfGlyphs || manager.extraLineFragmentTextContainer === container
        }
        return line.location > 0
    }
}

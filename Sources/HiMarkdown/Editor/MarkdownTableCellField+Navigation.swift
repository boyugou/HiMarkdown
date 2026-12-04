import AppKit

extension MarkdownTableCellField {
    /// An isolated quote grid has no document insertion point. Accept or
    /// discard its draft in place so subsequent typing stays in the visible cell.
    func finishIsolatedQuotedCell(in editor: NSTextView, commit: Bool) -> Bool {
        guard let host = superview as? MarkdownTextView, let context = editContext,
              let range = host.quoteTableRange(at: context.carrierLocation),
              host.editableCaretBesideFrozenTable(range, forward: true) == nil else { return false }
        if commit {
            host.markdownContainer?.saveCurrentTableCell()
        } else {
            editor.string = context.initialText
            editor.undoManager?.removeAllActions()
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            reportPendingChanges(false)
        }
        return true
    }

    private struct InsertionLine {
        let rect: NSRect
        let hasPreviousLine: Bool
        let hasFollowingLine: Bool
    }

    /// Wrapped cell text keeps native vertical caret movement. Only the first
    /// and last visual lines hand the arrow to table-row navigation; a selection
    /// keeps the text view's native collapse behavior.
    func canMoveVerticallyWithinCell(_ editor: NSTextView, forward: Bool) -> Bool {
        guard editor.selectedRange().length == 0 else { return true }
        guard let line = insertionLine(in: editor) else { return false }
        return forward ? line.hasFollowingLine : line.hasPreviousLine
    }

    /// Keep the insertion line in the document viewport after a focus handoff.
    /// A wrapped cell can start on screen while its caret is several lines below it.
    func revealInsertionLine(in host: MarkdownTextView) {
        guard let editor = currentEditor() as? NSTextView, let line = insertionLineRect(in: editor) else { return }
        let rect = host.convert(line, from: editor)
        let visible = host.visibleRect
        guard rect.height > 0, !visible.isEmpty else { return }
        // Reveal one line without pulling the document horizontally.
        let band = NSRect(x: visible.midX, y: rect.minY, width: 1, height: min(rect.height, visible.height))
        if !visible.contains(band) { host.scrollToVisible(band) }
    }

    /// Rewrapping a draft can move its insertion line beyond the field's clip.
    /// Scroll only the native field's clip while keeping the selection and marked text.
    func revealInsertionLineAfterReflow(in editor: NSTextView) {
        let selection = editor.selectedRange()
        guard selection.length == 0, !editor.hasMarkedText(),
              let clip = editor.superview as? NSClipView, let line = insertionLineRect(in: editor) else { return }
        let viewport = editor.convert(clip.bounds, from: clip)
        guard line.height > 0, viewport.height > 0 else { return }
        if line.minY < viewport.minY || line.maxY > viewport.maxY {
            editor.scrollRangeToVisible(selection)
        }
    }

    private func insertionLineRect(in editor: NSTextView) -> NSRect? {
        insertionLine(in: editor)?.rect.offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
    }

    private func insertionLine(in editor: NSTextView) -> InsertionLine? {
        let location = editor.selectedRange().location
        let length = editor.textStorage?.length ?? 0
        guard location != NSNotFound, let manager = editor.layoutManager,
              let container = editor.textContainer else { return nil }
        manager.ensureLayout(for: container)
        let caret = min(location, length)
        // A trailing newline has an insertion line without a glyph. At a soft
        // wrap, affinity identifies which side of the shared offset owns it.
        if caret == length, manager.extraLineFragmentTextContainer === container {
            return InsertionLine(rect: manager.extraLineFragmentRect, hasPreviousLine: length > 0, hasFollowingLine: false)
        }
        guard length > 0 else { return nil }
        let probe = caret > 0 && (caret == length || editor.selectionAffinity == .upstream) ? caret - 1 : caret
        let glyph = manager.glyphIndexForCharacter(at: min(probe, length - 1))
        var line = NSRange()
        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        return InsertionLine(rect: rect, hasPreviousLine: line.location > 0,
                             hasFollowingLine: NSMaxRange(line) < manager.numberOfGlyphs || manager.extraLineFragmentTextContainer === container)
    }
}

extension MarkdownTextView {
    /// A keyboard dismissal returns focus to the document. A mouse dismissal
    /// leaves focus to the clicked control. Preserve the viewport through the
    /// responder change because the document selection can be offscreen.
    func finishTableCellKeyboardEditing(commit: Bool) {
        let scrollView = enclosingScrollView
        let origin = scrollView?.contentView.bounds.origin
        dismissTableCellEditor(commit: commit)
        window?.makeFirstResponder(self)
        if let scrollView, let origin, scrollView.contentView.bounds.origin != origin {
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }
}

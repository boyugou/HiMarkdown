import AppKit

struct TableCellVerticalArrival {
    let column: CGFloat?
    let forward: Bool
}

extension MarkdownTableCellField {
    var documentHistoryWhenClean: UndoManager? {
        guard restoresDocumentHistory, !didCommit, !hasPendingChanges, let editor = currentEditor() as? NSTextView,
              !editor.hasMarkedText(), let host = superview as? MarkdownTextView else { return nil }
        return host.undoManager
    }

    func performDocumentHistory(redo: Bool) {
        guard let manager = documentHistoryWhenClean, redo ? manager.canRedo : manager.canUndo,
              let host = superview as? MarkdownTextView else { return }
        host.finishTableCellKeyboardEditing(commit: false)
        if redo { manager.redo() } else { manager.undo() }
        if host.activeTableCellField == nil { host.updateTableToolbar() }
    }

    /// Accept or discard an isolated grid's draft in place so subsequent
    /// typing stays in the visible cell.
    func finishDraftInPlace(commit: Bool) {
        guard let host = superview as? MarkdownTextView, let context = editContext,
              let editor = currentEditor() as? NSTextView else { return }
        if commit {
            host.markdownContainer?.saveCurrentTableCell()
        } else {
            editor.string = context.initialText
            editor.undoManager?.removeAllActions()
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            reportPendingChanges(false)
        }
    }

    private struct InsertionLine {
        let rect: NSRect
        let start: Int
        let followingLineStart: Int?
    }

    /// Wrapped cell text keeps native vertical caret movement. Only the first
    /// and last visual lines hand the arrow to table-row navigation; a selection
    /// keeps the text view's native collapse behavior.
    func canMoveVerticallyWithinCell(_ editor: NSTextView, forward: Bool) -> Bool {
        guard editor.selectedRange().length == 0 else { return true }
        guard let line = insertionLine(in: editor) else { return false }
        return forward ? line.followingLineStart != nil : line.start > 0
    }

    func insertionColumn(in editor: NSTextView) -> CGFloat? {
        if let preferred = (editor as? MarkdownTableNativeFieldEditor)?.preferredVerticalColumn { return preferred }
        guard let window else { return nil }
        let caret = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: nil)
        guard caret.height > 0, caret.minX.isFinite else { return nil }
        return convert(window.convertFromScreen(caret).origin, from: nil).x
    }

    /// Enter the nearest visual line from the neighboring row. Hit-test the
    /// native field after it has laid out so wrapping and alignment decide the
    /// destination just as they do for a mouse click.
    func placeVerticalCaret(_ arrival: TableCellVerticalArrival) {
        guard let editor = currentEditor() as? NSTextView else { return }
        let end = editor.textStorage?.length ?? 0
        let edge = arrival.forward ? 0 : end
        editor.setSelectedRange(NSRange(location: edge, length: 0), affinity: .downstream, stillSelecting: false)
        if let column = arrival.column, let native = editor as? MarkdownTableNativeFieldEditor {
            keepVerticalColumn(column, in: native)
        }
        revealInsertionLineAfterReflow(in: editor)
    }

    /// The native editor chooses the visual line. Restore the intended x on
    /// that line after a short row or fragment temporarily clamps the caret.
    func keepVerticalColumn(_ column: CGFloat, in editor: MarkdownTableNativeFieldEditor) {
        defer { editor.rememberVerticalColumn(column) }
        guard let line = insertionLine(in: editor) else { return }
        let x = editor.convert(NSPoint(x: column, y: 0), from: self).x
        let y = line.rect.midY + editor.textContainerOrigin.y
        let hit = editor.characterIndexForInsertion(at: NSPoint(x: x, y: y))
        let next = line.followingLineStart
        let breakStart = next.flatMap { hardLineBreakStart(before: $0, in: editor.string as NSString) }
        let end = breakStart ?? next ?? editor.textStorage?.length ?? 0
        let selection = NSRange(location: max(line.start, min(hit, end)), length: 0)
        // A soft wrap shares one offset between both visual lines. Keep a
        // caret reached at the right edge of the first line on that line.
        let affinity: NSSelectionAffinity = selection.location == next ? .upstream : .downstream
        if selection != editor.selectedRange() || affinity != editor.selectionAffinity {
            editor.setSelectedRange(selection, affinity: affinity, stillSelecting: false)
        }
    }

    /// Reveal the caret inside the cell first, then reveal its on-grid
    /// position in the document. Each viewport scrolls independently.
    func revealInsertionLine(in host: MarkdownTextView) {
        guard let editor = currentEditor() as? NSTextView,
              let clip = host.enclosingScrollView?.contentView else { return }
        defer { host.markdownContainer?.rememberTableCellViewport() }
        let cell = clip.convert(frame, from: host)
        let line = insertionLineRect(in: editor)
        if let line {
            revealInsertionLineAfterReflow(in: editor, line: line)
        }

        // When coming back from another part of the document, show the
        // entire cell if it fits. For a tall row, prioritize the caret.
        if !clip.bounds.intersects(cell), cell.height <= clip.bounds.height {
            clip.revealVertically(cell)
        } else if let line {
            let onGrid = clip.convert(line, from: editor).intersection(cell)
            clip.revealVertically(onGrid.isEmpty ? cell : onGrid)
        } else if !clip.bounds.intersects(cell) {
            clip.revealVertically(cell)
        }
    }

    /// Rewrapping a draft can move its insertion line beyond the field's clip.
    func revealInsertionLineAfterReflow(in editor: NSTextView) {
        guard let line = insertionLineRect(in: editor) else { return }
        revealInsertionLineAfterReflow(in: editor, line: line)
    }

    private func revealInsertionLineAfterReflow(in editor: NSTextView, line: NSRect) {
        guard editor.selectedRange().length == 0 || editor.hasMarkedText(),
              let clip = editor.superview as? NSClipView else { return }
        clip.revealVertically(clip.convert(line, from: editor))
    }

    func insertionLineRect(in editor: NSTextView) -> NSRect? {
        insertionLine(in: editor)?.rect.offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
    }

    private func insertionLine(in editor: NSTextView) -> InsertionLine? {
        insertionLine(in: editor, at: editor.selectedRange().location, affinity: editor.selectionAffinity)
    }

    private func insertionLine(
        in editor: NSTextView,
        at location: Int,
        affinity: NSSelectionAffinity
    ) -> InsertionLine? {
        let length = editor.textStorage?.length ?? 0
        guard location != NSNotFound, let manager = editor.layoutManager,
              let container = editor.textContainer else { return nil }
        manager.ensureLayout(for: container)
        let caret = min(location, length)
        // A trailing newline has an insertion line without a glyph. At a soft
        // wrap, affinity identifies which side of the shared offset owns it.
        if caret == length, manager.extraLineFragmentTextContainer === container {
            return InsertionLine(rect: manager.extraLineFragmentRect, start: length, followingLineStart: nil)
        }
        guard length > 0 else { return nil }
        let upstreamWrap = affinity == .upstream && hardLineBreakStart(before: caret, in: editor.string as NSString) ==
            nil
        let probe = caret > 0 && (caret == length || upstreamWrap) ? caret - 1 : caret
        let glyph = manager.glyphIndexForCharacter(at: min(probe, length - 1))
        var line = NSRange()
        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        let nextGlyph = NSMaxRange(line)
        let nextStart: Int?
        if nextGlyph < manager.numberOfGlyphs {
            nextStart = manager.characterIndexForGlyph(at: nextGlyph)
        } else {
            nextStart = manager.extraLineFragmentTextContainer === container ? length : nil
        }
        return InsertionLine(
            rect: rect,
            start: manager.characterIndexForGlyph(at: line.location),
            followingLineStart: nextStart
        )
    }

    private func hardLineBreakStart(before offset: Int, in source: NSString) -> Int? {
        guard offset > 0, let scalar = UnicodeScalar(source.character(at: offset - 1)),
              CharacterSet.newlines.contains(scalar) else { return nil }
        if scalar == "\n", offset > 1, source.character(at: offset - 2) == 0x0D { return offset - 2 }
        return offset - 1
    }
}

private extension NSClipView {
    /// Avoid cascading NSTextView's scroll request through ancestor clips.
    func revealVertically(_ rect: NSRect) {
        guard bounds.height > 0, rect.height > 0, rect.minY.isFinite, rect.maxY.isFinite else { return }
        var proposed = bounds
        if rect.minY < bounds.minY {
            proposed.origin.y = rect.minY
        } else if rect.maxY > bounds.maxY {
            proposed.origin.y = min(rect.minY, rect.maxY - bounds.height)
        } else {
            return
        }
        let origin = constrainBoundsRect(proposed).origin
        guard origin != bounds.origin else { return }
        scroll(to: origin)
        if let scrollView = enclosingScrollView, scrollView.contentView === self {
            scrollView.reflectScrolledClipView(self)
        }
    }
}

extension MarkdownTextView {
    /// Cell commands resume writing at a visible insertion point beside the
    /// grid. Document commands use the existing document selection policy.
    func finishTableCellKeyboardEditing(commit: Bool, towardFollowingText: Bool? = nil) {
        var destination: Int?
        var paragraph: MarkdownBlockEdit?
        if let towardFollowingText, let field = activeTableCellField, let context = field.editContext,
           let table = frozenTableBlock(containing: context.carrierLocation) {
            let source = string as NSString
            let terminalParagraph = MarkdownTableEditor.paragraphAfterTerminalTable(in: source, tableRange: table)
            if commit, towardFollowingText {
                paragraph = terminalParagraph
                if paragraph == nil {
                    destination = writingCaretBesideTable(table, forward: true)
                    if destination == nil {
                        paragraph = MarkdownTableEditor.paragraphAfterTableBeforeFollowingBlock(
                            in: source,
                            tableRange: table
                        )
                    }
                }
            } else {
                func followingCaret() -> Int? {
                    if let caret = writingCaretBesideTable(table, forward: true) { return caret }
                    let existing = terminalParagraph
                        ?? MarkdownTableEditor.paragraphAfterTableBeforeFollowingBlock(in: source, tableRange: table)
                    guard let existing, existing.replacementString.isEmpty else { return nil }
                    return existing.selectedRangeAfterEdit.location
                }
                destination = towardFollowingText
                    ? followingCaret() ?? writingCaretBesideTable(table, forward: false)
                    : writingCaretBesideTable(table, forward: false) ?? followingCaret()
            }
            if paragraph == nil, destination == nil {
                field.finishDraftInPlace(commit: commit)
                return
            }
        }
        let scrollView = enclosingScrollView
        let origin = scrollView?.contentView.bounds.origin
        dismissTableCellEditor(commit: commit, documentCaret: destination, paragraphAfterTable: paragraph)
        window?.makeFirstResponder(self)
        if let scrollView, let origin, scrollView.contentView.bounds.origin != origin {
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        if destination != nil || paragraph != nil { scrollRangeToVisible(selectedRange()) }
    }
}

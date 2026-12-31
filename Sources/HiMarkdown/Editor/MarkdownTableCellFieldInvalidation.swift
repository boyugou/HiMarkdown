import AppKit

enum TableCellSaveOption {
    static let continueEditing = "continueEditingTableCell"
}

extension MarkdownTextView {
    func cancelPendingTableCellOpen() {
        pendingTableCellOpen = nil
    }

    /// Keep the host in the responder chain while AppKit releases the previous
    /// field. An already queued key can arrive before the dispatch callback.
    func scheduleTableCellOpen(_ open: @escaping (MarkdownTextView) -> Void) {
        let scheduled = pendingTableCellOpen != nil
        pendingTableCellOpen = open
        if let window, window.firstResponder !== self, !window.makeFirstResponder(self) {
            cancelPendingTableCellOpen()
            return
        }
        if !scheduled {
            DispatchQueue.main.async { [weak self] in self?.openPendingTableCell() }
        }
    }

    /// The first key and the next run loop turn consume the same request.
    /// A newer click replaces it and a foreign edit or focus change cancels it.
    @discardableResult
    func openPendingTableCell() -> MarkdownTableNativeFieldEditor? {
        guard let open = pendingTableCellOpen else { return nil }
        pendingTableCellOpen = nil
        guard window?.firstResponder === self else { return nil }
        isOpeningTableCell = true
        defer { isOpeningTableCell = false }
        open(self)
        guard let editor = activeTableCellField?.currentEditor() as? MarkdownTableNativeFieldEditor,
              window?.firstResponder === editor else { return nil }
        return editor
    }

    /// A key may reach the responder before the dispatch callback. Text input
    /// services can also send a new insertion or composition without a key.
    /// Never redirect an explicit document range to an unrelated cell offset.
    func deliverToPendingTableCell(_ input: (MarkdownTableNativeFieldEditor) -> Void) -> Bool {
        guard pendingTableCellOpen != nil else { return false }
        if let editor = openPendingTableCell() { input(editor) }
        // Even if the grid disappeared, leave the previous document selection intact.
        return true
    }
}

extension NSWindow {
    var hasFocusedTableCellDraft: Bool {
        guard let editor = firstResponder as? MarkdownTableNativeFieldEditor,
              let field = editor.owningCell, !field.didCommit, let context = field.editContext else { return false }
        return editor.hasMarkedText() || !editor.string.isLiterallyEqual(to: context.initialText)
    }

    func discardFocusedTableCellDraft() {
        let editor = firstResponder as? MarkdownTableNativeFieldEditor
        editor?.owningCell?.discardEditingOnClose()
    }
}

/// The cell-field invalidation seam: an open `MarkdownTableCellField` holds
/// coordinates snapshotted at open time, so document mutations that do not
/// originate from the field must either commit it first (same-document
/// flows) or disarm it (foreign/stale flows) before its focus-loss commit
/// can write through stale offsets.
extension MarkdownTableCellField {
    /// Accept the visible input-method text before using it for an explicit
    /// editor command. The next keystroke then uses the caret and cannot
    /// replace a candidate that has already been saved or formatted.
    func acceptEditingText(in editor: NSTextView?) -> String {
        guard let editor else { return stringValue }
        editor.commitInputMethodComposition()
        return editor.string
    }

    fileprivate func discardEditingOnClose() {
        guard let host = superview as? MarkdownTextView, host.activeTableCellField === self else { return }
        host.dismissTableCellEditor(commit: false)
    }

    /// Disarms the pending commit: a foreign storage mutation (Replace All,
    /// image drop, undo of an earlier change) invalidated this field's
    /// snapshotted coordinates. The field is removed on the next runloop
    /// turn; this makes the window in between commit-proof.
    func invalidateForForeignEdit() {
        didCommit = true
    }
}

extension MarkdownTextViewContainer {
    /// The overlay follows the rendered grid while the native field retains
    /// its draft, selected range, undo manager and input-method state.
    func refreshActiveTableCellLayout(previousSettings: EditorRenderSettings?) {
        guard !isSavingTableCell, !isDeferringWidthTracking,
              let field = textView.activeTableCellField, !field.didCommit,
              let current = field.editContext, let editor = field.currentEditor() as? NSTextView else { return }
        // A new width discards the layout. Until the text above the table has
        // its lines again, the table's position is an estimate, and the field
        // would stay there when the table moves.
        ensureLayoutThroughSourceLocation(current.carrierLocation)
        guard let updated = textView.relaidOutTableCell(current) else {
            // A width change can leave too little room to lay out the grid.
            // Finish the draft outside the render transaction if it is gone.
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self, let field, textView.activeTableCellField === field,
                      !field.didCommit, textView.relaidOutTableCell(current) == nil else { return }
                textView.dismissTableCellEditor(commit: true)
            }
            return
        }
        field.updateLayout(updated, editor: editor, refreshAppearance: previousSettings != renderSettings)
        textView.updateTableToolbar()
    }

    /// The cell that is being edited, and how far its top is below the top of the page.
    struct TableCellOnPage {
        weak var field: MarkdownTableCellField?
        let distance: CGFloat
    }

    func tableCellOnPage() -> TableCellOnPage? {
        guard !isDeferringWidthTracking, let field = textView.activeTableCellField, !field.didCommit,
              let cell = field.editContext?.cellFrame,
              let clip = scrollView.contentView as? MarkdownWritingClipView else { return nil }
        return TableCellOnPage(field: field, distance: cell.minY - clip.readingOrigin(textVersion: textVersion).y)
    }

    /// Text above the table can get another height, for example with a new width. The cell stays
    /// where the person sees it.
    func putBack(_ cell: TableCellOnPage) {
        guard let field = cell.field, textView.activeTableCellField === field,
              let frame = field.editContext?.cellFrame,
              let clip = scrollView.contentView as? MarkdownWritingClipView else { return }
        let top = frame.minY - cell.distance
        guard abs(top - clip.readingOrigin(textVersion: textVersion).y) > 0.5 else { return }
        clip.scroll(toReadingOrigin: NSPoint(x: clip.bounds.minX, y: top), textVersion: textVersion)
    }

    /// A character edit landed in the storage while a cell field is open.
    /// Every field-originated mutation dismisses the field BEFORE applying
    /// (commit, toolbar ops, click-away), so an edit observed here is
    /// foreign — Replace All, an image drop, undo of an earlier change —
    /// and the field's snapshotted coordinates are stale. Disarm its commit
    /// synchronously (commit-proof from this instant) and remove it on the
    /// next turn (responder changes don't belong inside a storage edit
    /// transaction). A render's full apply replaces characters
    /// byte-identically (editedCharacters, delta 0) and a document swap
    /// dismisses explicitly — neither is foreign.
    func cancelTableCellEditorAfterForeignEdit() {
        guard !isApplyingRendering, !isApplyingExternalUpdate, !isSavingTableCell else { return }
        textView.cancelPendingTableCellOpen()
        guard let field = textView.activeTableCellField else { return }
        field.invalidateForForeignEdit()
        // Dismiss only the instance that was disarmed: a commit's own
        // storage edit fires this while its field is still installed, and
        // Tab navigation opens the NEXT cell's field on a deferred turn —
        // an unconditional dismissal could land after that open and kill
        // the fresh editor.
        RunLoop.main.perform { [weak self, weak field] in
            MainActor.assumeIsolated {
                guard let self, let field, self.textView.activeTableCellField === field else { return }
                self.textView.dismissTableCellEditor(commit: false)
            }
        }
    }

    /// Accepts the text that an input method is still composing, and gives it to
    /// the document: marked text is only in the view.
    func confirmComposition() {
        let wasComposing = textView.hasMarkedText()
        textView.finishFormattedComposition()
        textView.commitInputMethodComposition()
        guard wasComposing, let coordinator = textView.delegate as? MarkdownEditorCoordinator,
              !coordinator.currentText.isLiterallyEqual(to: textView.string) else { return }
        textView.didChangeText()
    }

    /// Settles active editor input before saving, switching tabs or finding
    /// text. A manual save can keep the table cell field open.
    @objc func commitPendingEditorEdits(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            guard textView.window === window else { return }
        } else {
            guard isCommandTargetWindow else { return }
        }
        confirmComposition()
        if notification.userInfo?[TableCellSaveOption.continueEditing] as? Bool == true {
            saveCurrentTableCell()
        } else if let cellEditor = textView.activeTableCellField?.currentEditor(),
                  textView.window?.firstResponder === cellEditor {
            textView.finishTableCellKeyboardEditing(commit: true)
        } else {
            textView.dismissTableCellEditor(commit: true)
        }
    }

    /// Keep the native field and its undo history through a manual save. If the
    /// new text resizes the grid, move the same field to its updated cell.
    func saveCurrentTableCell() {
        guard !isSavingTableCell, let field = textView.activeTableCellField, !field.didCommit,
              let context = field.editContext, let editor = field.currentEditor() as? NSTextView else { return }
        let version = textVersion
        let draft = field.acceptEditingText(in: editor)
        guard textVersion == version, textView.activeTableCellField === field, !field.didCommit,
              !draft.isLiterallyEqual(to: context.initialText) else { return }
        isSavingTableCell = true
        defer { isSavingTableCell = false }
        textView.applyTableCellEdit(
            carrierLocation: context.carrierLocation,
            sourceRow: context.sourceRow,
            column: context.column,
            newText: draft,
            quotedSourceRange: context.quotedSourceRange
        )
        guard let updated = textView.makeTableCellContext(
            carrierLocation: context.carrierLocation,
            displayRow: context.displayRow,
            displayColumn: context.column
        ) else {
            textView.dismissTableCellEditor(commit: false)
            return
        }
        field.updateLayout(updated, editor: editor, refreshAppearance: false)
        textView.updateTableToolbar()
        field.reportPendingChanges(false)
    }
}

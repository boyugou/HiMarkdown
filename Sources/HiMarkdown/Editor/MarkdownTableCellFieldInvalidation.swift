import AppKit

/// The cell-field invalidation seam: an open `MarkdownTableCellField` holds
/// coordinates snapshotted at open time, so document mutations that do not
/// originate from the field must either commit it first (same-document
/// flows) or disarm it (foreign/stale flows) before its focus-loss commit
/// can write through stale offsets.
extension MarkdownTableCellField {
    /// Disarms the pending commit: a foreign storage mutation (Replace All,
    /// image drop, undo of an earlier change) invalidated this field's
    /// snapshotted coordinates. The field is removed on the next runloop
    /// turn; this makes the window in between commit-proof.
    func invalidateForForeignEdit() {
        didCommit = true
    }
}

extension MarkdownTextViewContainer {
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
        guard !isApplyingRendering, !isApplyingExternalUpdate,
              let field = textView.activeTableCellField else { return }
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

    /// Commits this editor's open table cell field, if any. Posted before
    /// close/quit dirty checks (pending cell text must reach the document
    /// before "unsaved changes?" is decided) and before opening the find
    /// bar (the field's editor otherwise swallows the find action).
    @objc func commitPendingCellEdits() {
        textView.dismissTableCellEditor(commit: true)
    }
}

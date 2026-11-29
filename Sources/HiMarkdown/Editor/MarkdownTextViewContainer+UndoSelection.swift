import AppKit

extension MarkdownTextViewContainer {
    func configureStructuredSelectionUndo() {
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(restoreStructuredUndoSelection(_:)), name: name, object: nil
            )
        }
    }

    func registerStructuredSelectionUndo(from before: [NSValue], to after: [NSValue]) {
        textView.undoManager?.registerUndo(withTarget: self) { container in
            // Native text undo also updates the selection. Restore ours only
            // after the whole group, when all source ranges are valid again.
            container.pendingStructuredUndoSelection = before
            container.registerStructuredSelectionUndo(from: after, to: before)
        }
    }

    @objc private func restoreStructuredUndoSelection(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager,
              manager === textView.undoManager,
              let ranges = pendingStructuredUndoSelection else { return }
        pendingStructuredUndoSelection = nil
        textView.selectedRanges = ranges
    }
}

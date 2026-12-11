import AppKit

struct MarkdownStructuredUndoSelection {
    let ranges: [NSValue]
    let tableCell: (carrier: Int, row: Int, column: Int)?
    var revealsSelection = false
}

extension MarkdownTextViewContainer {
    func configureStructuredSelectionUndo() {
        for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(beginStructuredHistoryEdit(_:)), name: name, object: nil
            )
        }
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(restoreStructuredUndoSelection(_:)), name: name, object: nil
            )
        }
    }

    @objc private func beginStructuredHistoryEdit(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager,
              manager === textView.undoManager, beginStructuredEdit() else { return }
        structuredHistoryManager = manager
    }

    func registerStructuredSelectionUndo(
        from before: [NSValue], to after: [NSValue], restoringTableCell: TableCellEditContext? = nil,
        revealsSelection: Bool = false
    ) {
        let cell = restoringTableCell.map { ($0.carrierLocation, $0.displayRow, $0.column) }
        registerStructuredSelectionUndo(
            from: MarkdownStructuredUndoSelection(ranges: before, tableCell: cell, revealsSelection: revealsSelection),
            to: MarkdownStructuredUndoSelection(ranges: after, tableCell: nil, revealsSelection: revealsSelection)
        )
    }

    func registerStructuredSelectionUndo(from before: MarkdownStructuredUndoSelection, to after: MarkdownStructuredUndoSelection) {
        textView.undoManager?.registerUndo(withTarget: self) { container in
            // Native text undo also updates the selection. Restore ours only
            // after the whole group, when all source ranges are valid again.
            container.pendingStructuredUndoSelection = before
            container.registerStructuredSelectionUndo(from: after, to: before)
        }
    }

    @objc private func restoreStructuredUndoSelection(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager,
              manager === textView.undoManager || manager === structuredHistoryManager else { return }
        defer {
            if manager === structuredHistoryManager {
                structuredHistoryManager = nil
                finishStructuredEdit()
            }
        }
        guard let selection = pendingStructuredUndoSelection else { return }
        pendingStructuredUndoSelection = nil
        textView.selectedRanges = selection.ranges
        if selection.revealsSelection, let range = singleSelectedRange() {
            pendingSelectionReveal = (textVersion, range)
            scheduleMarkdownRendering(preservingSelection: true)
        }
        if let cell = selection.tableCell, !sourceCodeMode, textView.window?.firstResponder === textView {
            applyMarkdownRendering(preservingSelection: true, restoringTableCell: true)
            textView.moveCellEditor(toDisplayRow: cell.row, displayColumn: cell.column,
                                    carrierLocation: cell.carrier, caretAtStart: false, restoresDocumentHistory: true)
            if textView.activeTableCellField == nil { scheduleMarkdownRendering(preservingSelection: true) }
        }
    }
}

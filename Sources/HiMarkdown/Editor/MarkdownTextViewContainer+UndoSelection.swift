import AppKit

struct MarkdownStructuredUndoSelection {
    let ranges: [NSValue]
    let tableCell: (carrier: Int, row: Int, column: Int)?
    var revealsSelection = false
    var sourceCaret: Int? = nil
    var navigatedBlockEdge: Int?

    init(ranges: [NSValue], tableCell: (carrier: Int, row: Int, column: Int)?, revealsSelection: Bool = false) {
        self.ranges = ranges
        self.tableCell = tableCell
        self.revealsSelection = revealsSelection
    }

    init(
        tableCell: TableCellEditContext?,
        documentCaret: NSRange,
        source: String,
        lengthChange: Int = 0,
        missingCellLocation: Int? = nil
    ) {
        self.init(
            ranges: [NSValue(range: documentCaret)],
            tableCell: tableCell.map { ($0.carrierLocation, $0.displayRow, $0.column) }
        )
        if let tableCell {
            sourceCaret = tableCell.sourceRange(in: source, lengthChange: lengthChange)
                .map(NSMaxRange) ?? missingCellLocation
        }
    }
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
        guard let manager = notification.object as? UndoManager else { return }
        if let input = textView.activeTableCellField?.currentEditor() as? MarkdownTableNativeFieldEditor,
           input.undoManager === manager {
            input.cancelReplacementForHistory()
            return
        }
        guard manager === textView.undoManager, beginStructuredEdit() else { return }
        structuredHistoryManager = manager
        if textView.formattedComposition != nil { textView.discardReplacementForHistory() }
    }

    func registerStructuredSelectionUndo(
        from before: [NSValue], to after: [NSValue],
        revealsSelection: Bool = false, navigatedBlockEdge: Int? = nil
    ) {
        var previous = MarkdownStructuredUndoSelection(
            ranges: before,
            tableCell: nil,
            revealsSelection: revealsSelection
        )
        previous.navigatedBlockEdge = navigatedBlockEdge
        var next = MarkdownStructuredUndoSelection(ranges: after, tableCell: nil, revealsSelection: revealsSelection)
        next.navigatedBlockEdge = self.navigatedBlockEdge
        registerStructuredSelectionUndo(from: previous, to: next)
    }

    func registerStructuredSelectionUndo(
        from before: MarkdownStructuredUndoSelection,
        to after: MarkdownStructuredUndoSelection
    ) {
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
        let sourceCaret = sourceCodeMode ? selection.sourceCaret : nil
        if let sourceCaret {
            textView.setSelectedRange(NSRange(location: sourceCaret, length: 0))
        } else {
            textView.selectedRanges = selection.ranges
            if !sourceCodeMode { navigatedBlockEdge = selection.navigatedBlockEdge }
        }
        if selection.revealsSelection || sourceCaret != nil, let range = singleSelectedRange() {
            pendingSelectionReveal = (textVersion, range)
            scheduleMarkdownRendering(preservingSelection: true)
        }
        if let cell = selection.tableCell, !sourceCodeMode, textView.window?.firstResponder === textView {
            applyMarkdownRendering(preservingSelection: true, restoringTableCellAt: cell.carrier)
            textView.moveCellEditor(
                toDisplayRow: cell.row,
                displayColumn: cell.column,
                carrierLocation: cell.carrier,
                caretAtStart: false,
                restoresDocumentHistory: true
            )
            if textView.activeTableCellField == nil { scheduleMarkdownRendering(preservingSelection: true) }
        }
    }
}

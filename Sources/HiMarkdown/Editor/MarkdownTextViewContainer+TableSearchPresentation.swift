import AppKit

extension MarkdownTextViewContainer {
    /// Search and exact range navigation measure the selected text immediately
    /// after setting it. Finish a table's grid/source transition before that
    /// geometry is read. Dragging and moves within one revealed table keep the
    /// regular selection debounce.
    func tableSelectionChangesPresentation() -> Bool {
        guard !sourceCodeMode, !isApplyingExternalUpdate, !textView.hasMarkedText(),
              textView.renderedBlockSelectionGesture == nil, textView.activeTableCellField == nil,
              let previous = lastRenderedSnapshot?.activeRanges,
              let storage = textView.textStorage else { return false }
        let current = textView.selectedRanges.map(\.rangeValue)
        let renderIsCurrent = lastRenderedTextVersion == textVersion
        guard previous != current || !renderIsCurrent else { return false }
        // After a text edit, attributes can still describe the previous render.
        // They are a hint to refresh, never the source of the replacement range.
        if !tablesTouchedBySelection(current, markedBy: .hiMarkdownRenderedTable, in: storage).isEmpty {
            return true
        }
        let before = tablesTouchedBySelection(previous, markedBy: .hiMarkdownLiteralTable, in: storage)
        let after = tablesTouchedBySelection(current, markedBy: .hiMarkdownLiteralTable, in: storage)
        return !before.isSubset(of: after)
            || (!renderIsCurrent && !after.isEmpty && current.contains(where: { $0.length > 0 }))
    }

    func literalTableCaret(in activeRanges: [NSRange]) -> Int? {
        guard !isApplyingExternalUpdate, activeRanges.count == 1, let caret = activeRanges.first, caret.length == 0,
              let storage = textView.textStorage else { return nil }
        let isInLiteralTable = [caret.location, caret.location - 1].contains { index in
            (0..<storage.length).contains(index)
                && storage.attribute(.hiMarkdownLiteralTable, at: index, effectiveRange: nil) != nil
        }
        return isInLiteralTable ? caret.location : nil
    }

    private func tablesTouchedBySelection(
        _ selections: [NSRange],
        markedBy attribute: NSAttributedString.Key,
        in storage: NSTextStorage
    ) -> Set<NSRange> {
        let source = NSRange(location: 0, length: storage.length)
        var tables: Set<NSRange> = []
        for selection in selections {
            let isCaret = selection.length == 0
            guard !isCaret || attribute == .hiMarkdownLiteralTable else { continue }
            // A partially covered table must contain at least one endpoint.
            for index in [selection.location, NSMaxRange(selection) - 1] where NSLocationInRange(index, source) {
                guard storage.attribute(attribute, at: index, effectiveRange: nil) != nil else { continue }
                var table = NSRange()
                _ = storage.attribute(attribute, at: index, longestEffectiveRange: &table, in: source)
                if isCaret || MarkupVisibilityPolicy.isPartialSelection(selection, of: table) {
                    tables.insert(table)
                }
            }
        }
        return tables
    }
}

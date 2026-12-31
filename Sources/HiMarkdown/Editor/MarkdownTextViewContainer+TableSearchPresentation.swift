import AppKit

/// Source entry and a search match can look identical. Only a row being
/// typed can extend that presentation to the line below it.
struct MarkdownTableSourceInput {
    var isTyping = false
    var editEnd: Int?
    var rowEnd: Int?
    var navigationTarget: Int?
    var modeSwitchTarget: TableGridEditingTarget?
}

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

    func literalTableCaret(in activeRanges: [NSRange], resolution: ParseResolution) -> Int? {
        let input = tableSourceInput
        tableSourceInput.editEnd = nil
        tableSourceInput.rowEnd = nil
        guard !isApplyingExternalUpdate, !sourceCodeMode, activeRanges.count == 1,
              let caret = activeRanges.first, caret.length == 0, let storage = textView.textStorage,
              caret.location <= storage.length else { return nil }

        if let target = input.modeSwitchTarget, target.caret == caret.location,
           tableSwitchNeedsSource(target, resolution: resolution) { return caret.location }
        let typedHere = input.editEnd == caret.location && lastRenderedTextVersion != textVersion
        // The final column is already valid at the first dash of |---|-.
        // The remaining "--|" still belongs to the row being written.
        if typedHere {
            for index in resolution.blockIndex.candidateIndices(touching: caret) {
                let block = resolution.reparseBlocks[index]
                guard caret.location >= block.sourceRange.location, NSMaxRange(block.sourceRange) >= caret.location
                else { continue }
                switch block.kind {
                case .tableHeaderRow, .tableSeparatorRow, .tableDataRow, .quote:
                    tableSourceInput.rowEnd = caret.location
                    return caret.location
                default: continue
                }
            }
        }

        // Return starts a possible data row, including a borderless first
        // cell. Keep the preceding table visible as source for just this line.
        if let end = input.rowEnd, end > 0, end < caret.location,
           sourceTextStorage.isSourceLineBreak(at: end),
           storage.attribute(.hiMarkdownLiteralTable, at: end - 1, effectiveRange: nil) != nil {
            let start = sourceTextStorage.character(at: end) == 13 && end + 1 < storage.length
                && sourceTextStorage.character(at: end + 1) == 10 ? end + 2 : end + 1
            if caret.location == start || sourceTextStorage.lineStart(containing: caret.location) == start {
                tableSourceInput.rowEnd = end
                return end
            }
        }

        // A selection revealed by Find may collapse to a caret. That keeps
        // the match editable without starting a draft on the following line.
        let inLiteralTable = [caret.location, caret.location - 1].contains { index in
            (0..<storage.length).contains(index)
                && storage.attribute(.hiMarkdownLiteralTable, at: index, effectiveRange: nil) != nil
        }
        if inLiteralTable, input.rowEnd != nil { tableSourceInput.rowEnd = caret.location }
        return inLiteralTable ? caret.location : nil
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

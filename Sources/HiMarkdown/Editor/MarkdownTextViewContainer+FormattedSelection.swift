import AppKit

extension MarkdownTextViewContainer {
    func formattedSelection(in range: NSRange, copying: Bool = false) -> MarkdownFormattedSelection? {
        guard !sourceCodeMode, range.length > 0,
              let (document, spans) = inlineSelectionContext(for: range, includingCopiedReferences: copying)
        else { return nil }
        return MarkdownFormattedSelection(
            document: document,
            selection: range,
            spans: spans,
            syntaxOptions: syntaxOptions
        )
    }

    func replaceFormattedSelection(
        in range: NSRange, with text: String, actionName: String? = nil, revealSelection: Bool = false
    ) -> Bool {
        guard singleSelectedRange() == range else { return false }
        return replaceFormattedSelections(
            [(range: range, replacement: text)],
            actionName: actionName,
            revealSelection: revealSelection
        )
    }

    /// A deletion by a character, a word or a line, before the text view performs it.
    func deleteFormattedText(in range: NSRange) -> Bool {
        guard !isApplyingStructuredEdit, textView.isEditable, !textView.hasMarkedText(),
              textView.formattedComposition == nil, !sourceCodeMode,
              // Undo and Redo delete text as well, and know what to restore.
              textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true,
              let caret = singleSelectedRange(), caret.length == 0,
              caret.location == range.location || caret.location == NSMaxRange(range) else { return false }
        let target = textView.displayedInlineStep(in: range, from: caret) ?? range
        let edge = caret.location == range.location ? target.location : NSMaxRange(target)
        guard let deletion = formattedSelection(in: target)?.deletion(fromCaretAt: edge) else {
            guard target != range else { return false }
            apply(
                replacementString: "",
                replacementRange: target,
                selectedRangeAfterEdit: NSRange(location: target.location, length: 0)
            )
            return true
        }
        switch deletion {
        case .edit(let edit, let format):
            apply(edit)
            hold(target == range ? format : nil)
        case .select(let selection):
            textView.setSelectedRange(selection)
        }
        return true
    }

    func replaceFormattedSelections(
        _ replacements: [(range: NSRange, replacement: String)], actionName: String? = nil,
        revealSelection: Bool = false, leavesCaretAtFirstChange: Bool = false, protectsCodeFences: Bool = false
    ) -> Bool {
        guard !isApplyingStructuredEdit, textView.isEditable, !textView.hasMarkedText(),
              textView.formattedComposition == nil, !sourceCodeMode else { return false }
        var adjusted: [MarkdownBlockEdit] = []
        var proposedSelections: [NSRange] = []
        var changesFormatting = false
        var mustSelect = false
        var startsParagraph = false
        for (range, replacement) in replacements {
            let target = writingTarget(in: range)
            let change = target?.replacing(with: replacement)
            switch change {
            case .edit(let edit):
                if case .paragraph = target { startsParagraph = true }
                changesFormatting = true
                adjusted.append(edit)
                proposedSelections.append(range)
            case .select(let expanded):
                changesFormatting = true
                mustSelect = true
                proposedSelections.append(expanded)
            case nil:
                adjusted.append(MarkdownBlockEdit(
                    replacementRange: range, replacementString: replacement,
                    selectedRangeAfterEdit: NSRange(location: range.location + replacement.utf16.count, length: 0)
                ))
                proposedSelections.append(range)
            }
        }
        guard changesFormatting else { return false }
        let ordered = adjusted.sorted { $0.replacementRange.location < $1.replacementRange.location }
        let repairsOverlap = zip(ordered, ordered.dropFirst()).contains {
            NSMaxRange($0.replacementRange) > $1.replacementRange.location
        }
        if repairsOverlap || mustSelect {
            // Multiple carets may share one delimiter. Show the affected range
            // before changing the document instead of applying partial repairs.
            let visible = repairsOverlap ? proposedSelections + adjusted.map(\.replacementRange) : proposedSelections
            var merged: [NSRange] = []
            for range in visible.sorted(by: { $0.location < $1.location }) {
                if let previous = merged.last, NSMaxRange(previous) >= range.location {
                    merged[merged.count - 1] = NSUnionRange(previous, range)
                } else {
                    merged.append(range)
                }
            }
            textView.setSelectedRanges(merged.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
            return true
        }
        guard let first = ordered.first, let last = ordered.last else { return false }
        let earlierDelta = ordered.dropLast()
            .reduce(0) { $0 + $1.replacementString.utf16.count - $1.replacementRange.length }
        let caret = leavesCaretAtFirstChange
            ? first.selectedRangeAfterEdit
            : NSRange(location: last.selectedRangeAfterEdit.location + earlierDelta, length: 0)
        let edits = ordered.map { (range: $0.replacementRange, replacement: $0.replacementString) }
        if protectsCodeFences {
            let anchor = leavesCaretAtFirstChange ? first : last
            applyPasteReplacements(
                edits,
                caret: caret,
                anchoredAt: anchor.replacementRange.location,
                actionName: actionName
            )
        } else {
            applyStructuredReplacements(
                edits, selectedRangeAfterEdit: caret, actionName: actionName, revealsSelectionAfterEdit: revealSelection
            )
        }
        if startsParagraph { applyMarkdownRendering(preservingSelection: true) }
        return true
    }
}

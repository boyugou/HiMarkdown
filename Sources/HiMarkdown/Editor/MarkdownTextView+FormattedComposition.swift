import AppKit

struct MarkdownFormattedComposition {
    let originalSource: String
    let originalSelection: NSRange
    let originalText: String
    let formatting: MarkdownFormattedSelection
    var textVersion: Int
}

extension MarkdownTextView {
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let candidate = string as? String ?? (string as? NSAttributedString)?.string
        if candidate == "", let state = formattedComposition,
           commitFormattedComposition(with: state.originalText, replacing: replacementRange) {
            return
        }
        if !hasMarkedText(), let container = markdownContainer {
            formattedComposition = nil
            if replacementRange.location == NSNotFound { container.indentListItemCode(forTyping: string) }
            let selection = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
            if let candidate, !candidate.isEmpty, selection == self.selectedRange(),
               let formatting = container.formattedSelection(in: selection),
               let proposal = formatting.replacing(with: candidate) {
                switch proposal {
                case .select(let expanded):
                    setSelectedRange(expanded)
                    return
                case .edit:
                    let source = self.string as NSString
                    formattedComposition = MarkdownFormattedComposition(
                        originalSource: self.string, originalSelection: selection,
                        originalText: source.substring(with: selection), formatting: formatting,
                        textVersion: container.textVersion
                    )
                }
            }
        } else if formattedComposition?.textVersion != markdownContainer?.textVersion {
            formattedComposition = nil
        }
        let manager = undoManager
        let restoreUndoRegistration = formattedComposition != nil && manager?.isUndoRegistrationEnabled == true
        if restoreUndoRegistration { manager?.disableUndoRegistration() }
        if !hasMarkedText() { sourceBeforeComposition = self.string }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        if restoreUndoRegistration { manager?.enableUndoRegistration() }
        if let container = markdownContainer { formattedComposition?.textVersion = container.textVersion }
    }

    func finishFormattedComposition() {
        guard formattedComposition != nil else { return }
        unmarkText()
        inputContext?.discardMarkedText()
    }

    func commitFormattedComposition(with committed: String, replacing range: NSRange) -> Bool {
        guard let state = formattedComposition else { return false }
        formattedComposition = nil
        guard let container = markdownContainer, let storage = textStorage, hasMarkedText(),
              container.textVersion == state.textVersion else { return false }
        let marked = markedRange()
        guard range.location == NSNotFound || range == marked,
              marked.location == state.originalSelection.location,
              storage.length == state.originalSource.utf16.count - state.originalSelection.length + marked.length
        else { return false }

        // AppKit's provisional replacement has already used the raw source
        // range. Restore the source before registering the one semantic edit
        // that accepts the candidate, so Undo restores the real selection.
        container.withStructuredEdit {
            let manager = undoManager
            let restoreUndoRegistration = manager?.isUndoRegistrationEnabled == true
            if restoreUndoRegistration { manager?.disableUndoRegistration() }
            super.unmarkText()
            storage.replaceCharacters(in: marked, with: state.originalText)
            didChangeText()
            setSelectedRange(state.originalSelection)
            if restoreUndoRegistration { manager?.enableUndoRegistration() }

            guard !committed.isLiterallyEqual(to: state.originalText) else { return }
            switch state.formatting.replacing(with: committed) {
            case .edit(let edit):
                container.applyStructuredReplacements(
                    [(range: edit.replacementRange, replacement: edit.replacementString)],
                    selectedRangeAfterEdit: edit.selectedRangeAfterEdit, revealsSelectionAfterEdit: true
                )
            case .select(let expanded):
                setSelectedRange(expanded)
            case nil:
                container.applyStructuredReplacements(
                    [(range: state.originalSelection, replacement: committed)],
                    selectedRangeAfterEdit: NSRange(location: marked.location + committed.utf16.count, length: 0)
                )
            }
        }
        return true
    }
}

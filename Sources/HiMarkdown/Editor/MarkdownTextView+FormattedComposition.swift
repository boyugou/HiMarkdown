import AppKit
import MarkdownRender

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
        let previous = typingAttributes
        let range = hasMarkedText()
            ? markedRange()
            : (replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange)
        if let candidate, !candidate.isEmpty, let style = compositionStyle(for: range) {
            typingAttributes = style
        }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        typingAttributes = previous
        if restoreUndoRegistration { manager?.enableUndoRegistration() }
        if let container = markdownContainer { formattedComposition?.textVersion = container.textVersion }
    }

    /// A plain NSTextView uses its typing attributes for *each* candidate update.
    /// Match the text under the caret without copying hidden syntax, links or
    /// drawing attributes onto the input method's provisional string.
    private func compositionStyle(for range: NSRange) -> [NSAttributedString.Key: Any]? {
        guard let container = markdownContainer, let storage = textStorage,
              (0...storage.length).contains(range.location) else { return nil }
        let source = storage.string as NSString
        let start = range.location
        let followsText = start > 0 && source.character(at: start - 1) != 10 && source.character(at: start - 1) != 13
        // An empty final paragraph has no glyph. Its typing attributes already
        // carry the paragraph spacing chosen by the renderer.
        if !followsText, start == storage.length { return nil }
        let left = followsText ? start - 1 : -1
        let neighbors = range.length == 0 ? [left, start] : [start, left]
        for index in neighbors where index >= 0 && index < storage.length {
            let attrs = storage.attributes(at: index, effectiveRange: nil)
            guard let font = attrs[.font] as? NSFont, font.pointSize > 1,
                  attrs[.hiMarkdownFrozenBlockMarkup] == nil,
                  attrs[.hiMarkdownGeneratedBlockLine] == nil, attrs[.hiMarkdownRenderedTable] == nil,
                  attrs[.hiMarkdownInlineImageGlyph] == nil, attrs[.hiMarkdownBlockImageGlyph] == nil,
                  attrs[.attachment] == nil else { continue }
            var style: [NSAttributedString.Key: Any] = [.font: font]
            style[.paragraphStyle] = attrs[.paragraphStyle]
            style[.foregroundColor] = attrs[.foregroundColor]
            style[.baselineOffset] = attrs[.baselineOffset]
            return style
        }
        return container.sourceCodeMode
            ? container.renderer.sourceTypingAttributes(gutterWidth: 0)
            : container.renderer.bodyTypingAttributes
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

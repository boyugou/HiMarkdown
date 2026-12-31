import AppKit
import MarkdownRender

struct MarkdownFormattedComposition {
    var replacement: MarkdownMarkedReplacement
    /// Even an ordinary selection needs to survive a cancelled conversion.
    /// It may not need any Markdown repair when the conversion is accepted.
    let formatting: MarkdownWritingTarget?
    let navigatedBlockEdge: Int?
    var textVersion: Int
}

extension MarkdownTextView {
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if replacementRange.location == NSNotFound, deliverToPendingTableCell({
            $0.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }) { return }
        defer { if !hasMarkedText() { sourceBeforeComposition = nil } }
        let candidate = string as? String ?? (string as? NSAttributedString)?.string
        if candidate == "", commitFormattedComposition(with: nil, replacing: replacementRange) {
            return
        }
        if !hasMarkedText(), let container = markdownContainer {
            formattedComposition = nil
            if replacementRange.location == NSNotFound { container.indentListItemCode(forTyping: string) }
            let selection = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
            if let candidate, !candidate.isEmpty, selection == self.selectedRange(),
               (selection.length == 0 || self.selectedRanges.count == 1),
               MarkdownSelectionRangeValidator.isValid(selection, sourceLength: container.sourceTextStorage.length) {
                let formatting = container.writingTarget(in: selection)
                if case .select(let expanded) = formatting?.replacing(with: candidate) {
                    setSelectedRange(expanded)
                    return
                }
                if selection.length > 0 || formatting != nil {
                    var replacement = MarkdownMarkedReplacement(
                        source: self.string, selection: selection, replacing: selection
                    )
                    if case .paragraph(let paragraph) = formatting { replacement.provisionalParagraph = paragraph }
                    formattedComposition = MarkdownFormattedComposition(
                        replacement: replacement,
                        formatting: formatting,
                        navigatedBlockEdge: container.navigatedBlockEdge,
                        textVersion: container.textVersion
                    )
                }
            }
        } else if formattedComposition?.textVersion != markdownContainer?.textVersion {
            formattedComposition = nil
        } else if let storage = textStorage,
                  formattedComposition?.replacement.include(replacementRange, in: storage) == false {
            _ = commitFormattedComposition(with: nil, replacing: markedRange())
            return
        }
        let manager = undoManager
        let restoreUndoRegistration = formattedComposition != nil && manager?.isUndoRegistrationEnabled == true
        if restoreUndoRegistration { manager?.disableUndoRegistration() }
        var replacement = replacementRange
        if !hasMarkedText() {
            sourceBeforeComposition = formattedComposition.map { $0.replacement.originalSource as String } ?? self
                .string
            if case .paragraph(let paragraph) = formattedComposition?.formatting,
               let container = markdownContainer {
                // Give the input method its own row, leaving the line breaks
                // outside the marked range. Neither is published or undoable.
                let breaks = container.renderer.provisionalParagraphBreaks(
                    paragraph.replacementString, beforePanel: paragraph.replacementRange.location == 0
                )
                textStorage?.insert(breaks, at: paragraph.replacementRange.location)
                setSelectedRange(paragraph.selectedRangeAfterEdit)
                replacement = paragraph.selectedRangeAfterEdit
            }
        }
        let previous = typingAttributes
        let range = hasMarkedText()
            ? markedRange()
            : (replacement.location == NSNotFound ? self.selectedRange() : replacement)
        if case .paragraph(let paragraph) = formattedComposition?.formatting, let container = markdownContainer {
            let gap = container.renderer.gapAfterGeneratedBlock(
                in: container.sourceTextStorage, endingAt: paragraph.replacementRange.location
            )
            typingAttributes = container.renderer.paragraphTypingAttributes(gap: gap)
        } else if let candidate, !candidate.isEmpty, let style = typingStyle(for: range) {
            typingAttributes = style
        }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacement)
        typingAttributes = previous
        if restoreUndoRegistration { manager?.enableUndoRegistration() }
        if let container = markdownContainer { formattedComposition?.textVersion = container.textVersion }
    }

    func finishFormattedComposition() {
        guard formattedComposition != nil else { return }
        unmarkText()
        inputContext?.discardMarkedText()
    }

    func commitFormattedComposition(with replacement: String?, replacing range: NSRange) -> Bool {
        guard let composition = formattedComposition else { return false }
        formattedComposition = nil
        guard let container = markdownContainer, let storage = textStorage, hasMarkedText(),
              container.textVersion == composition.textVersion else { return false }
        var state = composition.replacement
        let includesTarget = state.include(range, in: storage)
        let candidate = includesTarget ? replacement : nil
        let target = includesTarget ? range : markedRange()
        guard let (draft, committed) = state.resolved(
            candidate, replacing: target, marked: markedRange(), in: storage
        ) else { return false }

        // AppKit's provisional replacement has already used the raw source
        // range. Restore the source before registering the one semantic edit
        // that accepts the candidate, so Undo restores the real selection.
        container.withStructuredEdit {
            let original = state.originalText
            withoutCompositionUndo {
                super.unmarkText()
                state.restore(original, over: draft, in: self, storage: storage)
                container.navigatedBlockEdge = composition.navigatedBlockEdge
            }

            guard !committed.isLiterallyEqual(to: original) else {
                if let candidate, !candidate.isEmpty {
                    setSelectedRange(NSRange(location: NSMaxRange(state.originalRange), length: 0))
                }
                return
            }
            if state.originalRange.length > 0,
               container.joinSelectedLines(in: state.originalRange, with: committed) { return }
            let formatting = state.originalSelection == state.originalRange
                ? composition.formatting
                : container.writingTarget(in: state.originalRange)
            switch formatting?.replacing(with: committed) {
            case .edit(let edit):
                container.applyStructuredReplacements(
                    [(range: edit.replacementRange, replacement: edit.replacementString)],
                    selectedRangeAfterEdit: edit.selectedRangeAfterEdit, revealsSelectionAfterEdit: true
                )
            case .select(let expanded):
                setSelectedRange(expanded)
            case nil:
                container.applyStructuredReplacements(
                    [(range: state.originalRange, replacement: committed)],
                    selectedRangeAfterEdit: NSRange(
                        location: state.originalRange.location + committed.utf16.count,
                        length: 0
                    )
                )
            }
        }
        if state.addedLength > 0 {
            container.applyMarkdownRendering(preservingSelection: true)
            // Cancellation removes a provisional line. With noncontiguous
            // layout, asking for the last glyph alone can return an estimated
            // Y above the table or contents list. Settle only the viewport.
            if committed.isEmpty, state.originalSelection.location == storage.length,
               let textContainer, !visibleRect.isEmpty {
                layoutManager?.ensureLayout(
                    forBoundingRect: container.visibleTextContainerRect(for: visibleRect), in: textContainer
                )
            }
        }
        return true
    }
}

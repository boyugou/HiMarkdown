import AppKit
import MarkdownRender

struct MarkdownFormattedComposition {
    let originalSource: String
    let originalSelection: NSRange
    let originalText: String
    let formatting: MarkdownWritingTarget
    let navigatedBlockEdge: Int?
    var textVersion: Int

    var provisionalRange: NSRange {
        if case .paragraph(let paragraph) = formatting { return paragraph.selectedRangeAfterEdit }
        return originalSelection
    }

    var addedLength: Int {
        if case .paragraph(let paragraph) = formatting { return paragraph.replacementString.utf16.count }
        return 0
    }

    /// An input method can convert a single syllable, leaving the rest of
    /// the draft outside its new marked range. The whole draft still belongs
    /// to this one replacement and must disappear on Undo.
    func resolved(
        _ replacement: String?, replacing range: NSRange, marked: NSRange, in storage: NSTextStorage
    ) -> (draft: NSRange, text: String)? {
        let length = storage.length - (originalSource.utf16.count - originalSelection.length) - addedLength
        let draft = NSRange(location: provisionalRange.location, length: length)
        let target = range.location == NSNotFound ? marked : range
        guard MarkdownSelectionRangeValidator.isValid(draft, sourceLength: storage.length),
              MarkdownSelectionRangeValidator.isValid(target, sourceLength: storage.length),
              marked.location >= draft.location, NSMaxRange(marked) <= NSMaxRange(draft),
              target.location >= draft.location, NSMaxRange(target) <= NSMaxRange(draft)
        else { return nil }
        if target == draft { return (draft, replacement ?? originalText) }
        let value = (storage.string as NSString).substring(with: draft)
        let local = NSRange(location: target.location - draft.location, length: target.length)
        guard let slice = Range(local, in: value) else { return nil }
        return (draft, value.replacingCharacters(in: slice, with: replacement ?? ""))
    }
}

extension MarkdownTextView {
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let candidate = string as? String ?? (string as? NSAttributedString)?.string
        if candidate == "", commitFormattedComposition(with: nil, replacing: replacementRange) {
            return
        }
        if !hasMarkedText(), let container = markdownContainer {
            formattedComposition = nil
            if replacementRange.location == NSNotFound { container.indentListItemCode(forTyping: string) }
            let selection = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
            if let candidate, !candidate.isEmpty, selection == self.selectedRange(),
               let formatting = container.writingTarget(in: selection),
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
                        navigatedBlockEdge: container.navigatedBlockEdge,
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
        var replacement = replacementRange
        if !hasMarkedText() {
            sourceBeforeComposition = self.string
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
        if case .paragraph = formattedComposition?.formatting, let container = markdownContainer {
            typingAttributes = container.renderer.bodyTypingAttributes
        } else if let candidate, !candidate.isEmpty, let style = compositionStyle(for: range) {
            typingAttributes = style
        }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacement)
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

    func commitFormattedComposition(with replacement: String?, replacing range: NSRange) -> Bool {
        guard let state = formattedComposition else { return false }
        formattedComposition = nil
        guard let container = markdownContainer, let storage = textStorage, hasMarkedText(),
              container.textVersion == state.textVersion else { return false }
        guard let (draft, committed) = state.resolved(
            replacement, replacing: range, marked: markedRange(), in: storage
        ) else { return false }

        // AppKit's provisional replacement has already used the raw source
        // range. Restore the source before registering the one semantic edit
        // that accepts the candidate, so Undo restores the real selection.
        container.withStructuredEdit {
            let manager = undoManager
            let restoreUndoRegistration = manager?.isUndoRegistrationEnabled == true
            if restoreUndoRegistration { manager?.disableUndoRegistration() }
            super.unmarkText()
            let temporary = NSRange(
                location: state.originalSelection.location,
                length: draft.length + state.addedLength
            )
            storage.replaceCharacters(in: temporary, with: state.originalText)
            didChangeText()
            setSelectedRange(state.originalSelection)
            container.navigatedBlockEdge = state.navigatedBlockEdge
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
                    selectedRangeAfterEdit: NSRange(
                        location: state.originalSelection.location + committed.utf16.count,
                        length: 0
                    )
                )
            }
        }
        if state.addedLength > 0 {
            container.applyMarkdownRendering(preservingSelection: true)
            // Cancelling at EOF removes the writing line. The insertion rect
            // now depends on the height at the first row of this same grid.
            if committed.isEmpty, state.originalSelection.location == storage.length,
               let grid = frozenTableBlock(containing: storage.length) {
                layoutManager?.ensureLayout(forCharacterRange: grid)
            }
        }
        return true
    }
}

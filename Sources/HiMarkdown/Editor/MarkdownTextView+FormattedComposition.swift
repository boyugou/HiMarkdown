import AppKit
import MarkdownRender

struct MarkdownFormattedComposition {
    let originalSource: NSString
    let originalSelection: NSRange
    var originalRange: NSRange
    /// Even an ordinary selection needs to survive a cancelled conversion.
    /// It may not need any Markdown repair when the conversion is accepted.
    let formatting: MarkdownWritingTarget?
    let navigatedBlockEdge: Int?
    var textVersion: Int

    var originalText: String {
        originalSource.substring(with: originalRange)
    }

    private func draft(in storage: NSTextStorage) -> NSRange {
        let start: Int
        if case .paragraph(let paragraph) = formatting {
            start = paragraph.selectedRangeAfterEdit.location
        } else {
            start = originalRange.location
        }
        let length = storage.length - (originalSource.length - originalRange.length) - addedLength
        return NSRange(location: start, length: length)
    }

    /// Reconversion can take a character on either side of the marked text.
    /// Remember the source it replaces separately from the selection Undo
    /// must restore. A temporary paragraph cannot extend into a drawn block.
    mutating func include(_ target: NSRange, in storage: NSTextStorage) -> Bool {
        if target.location == NSNotFound { return true }
        let current = draft(in: storage)
        guard MarkdownSelectionRangeValidator.isValid(current, sourceLength: storage.length),
              MarkdownSelectionRangeValidator.isValid(target, sourceLength: storage.length) else { return false }
        let left = max(0, current.location - target.location)
        let right = max(0, NSMaxRange(target) - NSMaxRange(current))
        if left == 0, right == 0 { return true }
        guard addedLength == 0, target.location <= NSMaxRange(current), NSMaxRange(target) >= current.location
        else { return false }
        let expanded = NSRange(location: originalRange.location - left, length: originalRange.length + left + right)
        guard Range(expanded, in: originalSource as String) != nil else { return false }
        originalRange = expanded
        return true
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
        let draft = draft(in: storage)
        let target = range.location == NSNotFound ? marked : range
        guard MarkdownSelectionRangeValidator.isValid(draft, sourceLength: storage.length),
              MarkdownSelectionRangeValidator.isValid(target, sourceLength: storage.length),
              marked.location >= draft.location, NSMaxRange(marked) <= NSMaxRange(draft),
              target.location >= draft.location, NSMaxRange(target) <= NSMaxRange(draft)
        else { return nil }
        // A converted syllable can be the only text still underlined. A
        // cancellation of that mark discards the rest of the draft as well.
        if replacement?.isEmpty != false, target == draft || target == marked { return (draft, originalText) }
        if target == draft, let replacement { return (draft, replacement) }
        let value = (storage.string as NSString).substring(with: draft)
        let local = NSRange(location: target.location - draft.location, length: target.length)
        guard let slice = Range(local, in: value) else { return nil }
        return (draft, value.replacingCharacters(in: slice, with: replacement ?? ""))
    }
}

extension MarkdownTextView {
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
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
                    formattedComposition = MarkdownFormattedComposition(
                        originalSource: self.string as NSString, originalSelection: selection, originalRange: selection,
                        formatting: formatting,
                        navigatedBlockEdge: container.navigatedBlockEdge,
                        textVersion: container.textVersion
                    )
                }
            }
        } else if formattedComposition?.textVersion != markdownContainer?.textVersion {
            formattedComposition = nil
        } else if let storage = textStorage,
                  formattedComposition?.include(replacementRange, in: storage) == false {
            _ = commitFormattedComposition(with: nil, replacing: markedRange())
            return
        }
        let manager = undoManager
        let restoreUndoRegistration = formattedComposition != nil && manager?.isUndoRegistrationEnabled == true
        if restoreUndoRegistration { manager?.disableUndoRegistration() }
        var replacement = replacementRange
        if !hasMarkedText() {
            sourceBeforeComposition = formattedComposition.map { $0.originalSource as String } ?? self.string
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
        guard var state = formattedComposition else { return false }
        formattedComposition = nil
        guard let container = markdownContainer, let storage = textStorage, hasMarkedText(),
              container.textVersion == state.textVersion else { return false }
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
            let manager = undoManager
            let restoreUndoRegistration = manager?.isUndoRegistrationEnabled == true
            if restoreUndoRegistration { manager?.disableUndoRegistration() }
            super.unmarkText()
            let temporary = NSRange(
                location: state.originalRange.location,
                length: draft.length + state.addedLength
            )
            let original = state.originalText
            storage.replaceCharacters(in: temporary, with: original)
            didChangeText()
            setSelectedRange(state.originalSelection)
            container.navigatedBlockEdge = state.navigatedBlockEdge
            if restoreUndoRegistration { manager?.enableUndoRegistration() }

            guard !committed.isLiterallyEqual(to: original) else {
                if let candidate, !candidate.isEmpty {
                    setSelectedRange(NSRange(location: NSMaxRange(state.originalRange), length: 0))
                }
                return
            }
            if state.originalRange.length > 0,
               container.joinSelectedLines(in: state.originalRange, with: committed) { return }
            let formatting = state.originalSelection == state.originalRange
                ? state.formatting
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

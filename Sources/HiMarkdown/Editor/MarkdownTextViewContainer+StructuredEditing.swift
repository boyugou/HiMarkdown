import AppKit

extension MarkdownTextViewContainer {
    func apply(_ edit: MarkdownInlineEdit, actionName: String? = nil) {
        apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            actionName: actionName
        )
    }

    func apply(_ edit: MarkdownBlockEdit, actionName: String? = nil) {
        apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            actionName: actionName
        )
    }

    /// - Parameter preservesScrollOrigin: when true, the editor's scroll position
    ///   is pinned across the edit. `insertText`/`setSelectedRange` both scroll
    ///   their target into view; for an edit whose caret is not where the user is
    ///   looking (a rendered task-checkbox toggle leaves the selection off-screen,
    ///   often `{0,0}`), that scroll would yank the viewport. The selection itself
    ///   is untouched; only the visible origin is held.
    /// - Parameter rewritesExistingLinesInPlace: asserts the replacement rewrites
    ///   only the lines `replacementRange` spans (e.g. a table cell edit), keeping
    ///   the incremental path — see `multilineEditNeedsFullReparse`.
    func apply(replacementString: String, replacementRange: NSRange, selectedRangeAfterEdit: NSRange, actionName: String? = nil, preservesScrollOrigin: Bool = false, rewritesExistingLinesInPlace: Bool = false) {
        commitInputMethodComposition()
        let source = textView.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(replacementRange, in: source) else {
            return
        }

        let editedLength = source.length - replacementRange.length + (replacementString as NSString).length
        guard MarkdownSelectionRangeValidator.isValid(selectedRangeAfterEdit, sourceLength: editedLength) else {
            return
        }

        isApplyingStructuredEdit = true
        defer { isApplyingStructuredEdit = false }

        recordPendingSourceEdit(affectedRange: replacementRange, editApplied: false)
        if Self.multilineEditNeedsFullReparse(replacement: replacementString, replacedText: source.substring(with: replacementRange), rewritesExistingLinesInPlace: rewritesExistingLinesInPlace) {
            recordPendingFullReparse()
        }
        if actionName != nil {
            // Explicit name -> break typing coalescing and label the entry, so
            // this structured edit is its own undo step (e.g. "Undo Move Line"
            // doesn't pull in adjacent typing). Edits without a name (return
            // auto-continuation, paired-delimiter typing, hard line break, ...)
            // intentionally inherit typing's coalescing; they are typing flow.
            textView.breakUndoCoalescing()
        }
        let preservedScrollOrigin = preservesScrollOrigin ? scrollView.contentView.bounds.origin : nil
        textView.insertText(replacementString, replacementRange: replacementRange)
        textView.setSelectedRange(selectedRangeAfterEdit)
        if let preservedScrollOrigin {
            scrollView.contentView.scroll(to: preservedScrollOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        if let actionName {
            textView.undoManager?.setActionName(L(actionName))
        }
        scheduleMarkdownRendering(preservingSelection: true)
    }

    func applyStructuredReplacements(
        _ replacements: [(range: NSRange, replacement: String)],
        selectedRangeAfterEdit: NSRange?,
        actionName: String? = nil,
        revealPastedSelection: Bool = false
    ) {
        commitInputMethodComposition()
        guard let orderedReplacements = validatedStructuredReplacements(replacements) else {
            return
        }

        isApplyingStructuredEdit = true
        defer { isApplyingStructuredEdit = false }

        // SINGULAR calls by design: test-pinned undo/rejection semantics.
        guard orderedReplacements.allSatisfy({
            textView.shouldChangeText(in: $0.range, replacementString: $0.replacement)
        }) else {
            return
        }

        let selectionBeforeEdit = textView.selectedRanges
        recordPendingSourceEdits(orderedReplacements.map(\.range))
        if orderedReplacements.contains(where: { Self.insertSpansMultipleLines($0.replacement) }) {
            recordPendingFullReparse()
        }
        textView.undoManager?.beginUndoGrouping()
        defer {
            // Same rule as `apply`: only name (and thereby separate) when the
            // caller asked for it; otherwise stay within the typing flow.
            if let actionName {
                textView.undoManager?.setActionName(L(actionName))
            }
            textView.undoManager?.endUndoGrouping()
        }

        for replacement in orderedReplacements {
            textView.textStorage?.replaceCharacters(in: replacement.range, with: replacement.replacement)
            textView.didChangeText()
        }

        if let selectedRangeAfterEdit {
            textView.setSelectedRange(selectedRangeAfterEdit)
            if revealPastedSelection {
                pendingPasteReveal = (textVersion, selectedRangeAfterEdit)
            }
        }
        registerStructuredSelectionUndo(from: selectionBeforeEdit, to: textView.selectedRanges)
        scheduleMarkdownRendering(preservingSelection: true)
    }

    private func validatedStructuredReplacements(
        _ replacements: [(range: NSRange, replacement: String)]
    ) -> [(range: NSRange, replacement: String)]? {
        guard !replacements.isEmpty else {
            return nil
        }

        let sourceLength = (textView.string as NSString).length
        let sourceOrderedReplacements = replacements.sorted {
            if $0.range.location == $1.range.location {
                return $0.range.length < $1.range.length
            }
            return $0.range.location < $1.range.location
        }

        guard sourceOrderedReplacements.allSatisfy({ validStructuredReplacementRange($0.range, sourceLength: sourceLength) }),
              !containsOverlappingStructuredReplacementRanges(sourceOrderedReplacements.map(\.range)) else {
            return nil
        }

        return sourceOrderedReplacements.reversed()
    }

    private func validStructuredReplacementRange(_ range: NSRange, sourceLength: Int) -> Bool {
        range.location != NSNotFound &&
            range.location >= 0 &&
            range.location <= sourceLength &&
            range.length >= 0 &&
            range.location + range.length <= sourceLength
    }

    private func containsOverlappingStructuredReplacementRanges(_ ranges: [NSRange]) -> Bool {
        guard ranges.count > 1 else {
            return false
        }

        for index in 1..<ranges.count {
            let previous = ranges[index - 1]
            let current = ranges[index]
            if current.location < previous.location + previous.length {
                return true
            }
        }

        return false
    }

    private func recordPendingSourceEdits(_ ranges: [NSRange]) {
        for range in ranges {
            recordPendingSourceEdit(affectedRange: range, editApplied: false)
        }
    }
}

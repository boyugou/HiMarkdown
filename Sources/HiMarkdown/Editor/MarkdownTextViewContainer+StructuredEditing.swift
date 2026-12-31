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
    ///   the narrow window; see `multilineEditReachesOtherLines`.
    func apply(
        replacementString: String,
        replacementRange: NSRange,
        selectedRangeAfterEdit: NSRange,
        actionName: String? = nil,
        preservesScrollOrigin: Bool = false,
        rewritesExistingLinesInPlace: Bool = false
    ) {
        textView.commitInputMethodComposition()
        let source = textView.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(replacementRange, in: source) else {
            return
        }

        let editedLength = source.length - replacementRange.length + (replacementString as NSString).length
        guard MarkdownSelectionRangeValidator.isValid(selectedRangeAfterEdit, sourceLength: editedLength) else {
            return
        }

        let preservedScrollOrigin = preservesScrollOrigin ? scrollView.contentView.bounds.origin : nil
        withStructuredEdit {
            recordPendingSourceEdit(affectedRange: replacementRange, editApplied: false)
            let reachesOtherLines = Self.multilineEditReachesOtherLines(
                replacement: replacementString,
                replacedText: source.substring(with: replacementRange),
                rewritesExistingLinesInPlace: rewritesExistingLinesInPlace
            )
            if actionName != nil {
                // Named commands get their own undo step. Typing commands such
                // as list continuation and auto-pairing inherit typing's coalescing.
                textView.breakUndoCoalescing()
            }
            textView.insertText(replacementString, replacementRange: replacementRange)
            if reachesOtherLines {
                recordPendingSourceEdit(affectedRange: replacementRange, reachesOtherLines: true)
            }
            textView.setSelectedRange(selectedRangeAfterEdit)
            if let actionName {
                textView.undoManager?.setActionName(L(actionName))
            }
        }
        if let preservedScrollOrigin {
            cancelTypewriterRecenter()
            scrollView.contentView.scroll(to: preservedScrollOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    func applyStructuredReplacements(
        _ replacements: [(range: NSRange, replacement: String)],
        selectedRangeAfterEdit: NSRange?,
        actionName: String? = nil,
        revealsSelectionAfterEdit: Bool = false,
        recordsSelectionUndo: Bool = true,
        writingEdgeAfterEdit: Int? = nil
    ) {
        textView.commitInputMethodComposition()
        guard let orderedReplacements = validatedStructuredReplacements(replacements) else {
            return
        }

        withStructuredEdit {
            // Individual approval calls preserve native undo and veto semantics.
            guard orderedReplacements.allSatisfy({
                textView.shouldChangeText(in: $0.range, replacementString: $0.replacement)
            }) else { return }

            let selectionBeforeEdit = textView.selectedRanges
            let previousEdge = navigatedBlockEdge
            recordPendingSourceEdits(orderedReplacements.map(\.range))
            textView.undoManager?.beginUndoGrouping()
            defer {
                if let actionName {
                    textView.undoManager?.setActionName(L(actionName))
                }
                textView.undoManager?.endUndoGrouping()
            }

            for replacement in orderedReplacements {
                textView.textStorage?.replaceCharacters(in: replacement.range, with: replacement.replacement)
                textView.didChangeText()
            }
            // The windows so far describe each replacement alone. Now that all are in the text, plan
            // for the text between the first and the last as well.
            if let first = orderedReplacements.map(\.range).min(by: { $0.location < $1.location }) {
                recordPendingSourceEdit(
                    affectedRange: first,
                    reachesOtherLines: orderedReplacements.count > 1
                        || orderedReplacements.contains { Self.insertSpansMultipleLines($0.replacement) }
                )
            }

            if let selectedRangeAfterEdit {
                textView.setSelectedRange(selectedRangeAfterEdit)
                navigatedBlockEdge = writingEdgeAfterEdit
                if revealsSelectionAfterEdit {
                    pendingSelectionReveal = (textVersion, selectedRangeAfterEdit)
                }
            }
            if recordsSelectionUndo {
                registerStructuredSelectionUndo(
                    from: selectionBeforeEdit,
                    to: textView.selectedRanges,
                    revealsSelection: revealsSelectionAfterEdit, navigatedBlockEdge: previousEdge
                )
            }
        }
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

        guard sourceOrderedReplacements.allSatisfy({ MarkdownSelectionRangeValidator.isValid(
                  $0.range,
                  sourceLength: sourceLength
              ) }),
              !containsOverlappingStructuredReplacementRanges(sourceOrderedReplacements.map(\.range)) else {
            return nil
        }

        return sourceOrderedReplacements.reversed()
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

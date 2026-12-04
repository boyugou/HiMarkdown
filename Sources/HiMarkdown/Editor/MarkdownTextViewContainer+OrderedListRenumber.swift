import AppKit

extension MarkdownTextViewContainer {
    /// Runs `structuralEdit` and the ordered-list renumber it may require as a
    /// single undo step, so one press of the triggering key (Return, Tab) is one
    /// Undo even when it both edits structure and renumbers siblings. The renumber
    /// is a no-op when every ordered run is already sequential.
    func withOrderedListRenumber(_ structuralEdit: () -> Void) {
        let selectionBefore = textView.selectedRanges
        let versionBefore = textVersion
        let undoManager = textView.undoManager
        undoManager?.beginUndoGrouping()
        structuralEdit()
        renumberOrderedListsIfNeeded()
        if textVersion != versionBefore {
            registerStructuredSelectionUndo(from: selectionBefore, to: textView.selectedRanges)
        }
        undoManager?.endUndoGrouping()
    }

    /// Renumbers any ordered-list run left non-sequential by the latest edit and
    /// maps the selection across the source changes. Because ordered markers render as
    /// their literal source text, the source numbers are what the reader sees, so
    /// they must be normalized after an insert, exit, or re-indent. Parses the
    /// live text (the cache is stale until the debounced render runs) so the run
    /// boundaries reflect the post-edit document.
    private func renumberOrderedListsIfNeeded() {
        let source = textView.string
        let text = source as NSString
        let document = currentParsedDocument(source: source)
        guard let result = MarkdownOrderedListRenumber.renumber(text: text, blocks: document.blocks, selection: textView.selectedRange()) else {
            return
        }
        applyStructuredReplacements(
            result.replacements.map { (range: $0.range, replacement: $0.replacement) },
            selectedRangeAfterEdit: result.adjustedSelection,
            recordsSelectionUndo: false
        )
    }
}

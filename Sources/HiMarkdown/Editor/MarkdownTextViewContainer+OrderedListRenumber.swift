import AppKit

extension MarkdownTextViewContainer {
    /// Applies the structural edit and any required sibling renumbering in one
    /// undo step, with the selection restored in both directions.
    func applyRenumberedEdit(_ edit: MarkdownBlockEdit, actionName: String? = nil, renumbersInSourceMode: Bool = true) {
        textView.commitInputMethodComposition()
        let previousSource = textView.string
        let previousDocument = sourceCodeMode && !renumbersInSourceMode
            ? nil
            : currentParsedDocument(source: previousSource)
        let selectionBefore = textView.selectedRanges
        let versionBefore = textVersion
        withStructuredEdit {
            let undoManager = textView.undoManager
            undoManager?.beginUndoGrouping()
            defer { undoManager?.endUndoGrouping() }

            apply(edit, actionName: actionName)
            guard textVersion != versionBefore else { return }
            if let previousDocument {
                renumberOrderedLists(after: edit, previousSource: previousSource, previousDocument: previousDocument)
            }
            registerStructuredSelectionUndo(from: selectionBefore, to: textView.selectedRanges)
        }
    }

    private func renumberOrderedLists(
        after edit: MarkdownBlockEdit,
        previousSource: String,
        previousDocument: ParsedMarkdown
    ) {
        let source = textView.string
        let document = currentParsedDocument(source: source)
        guard let result = MarkdownOrderedListRenumber.renumberAfterEdit(
            edit,
            previousText: previousSource as NSString,
            previousBlocks: previousDocument.blocks,
            text: source as NSString,
            blocks: document.blocks,
            selection: textView.selectedRange()
        ) else { return }
        applyStructuredReplacements(
            result.replacements.map { (range: $0.range, replacement: $0.replacement) },
            selectedRangeAfterEdit: result.adjustedSelection,
            recordsSelectionUndo: false
        )
    }
}

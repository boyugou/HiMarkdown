import AppKit

extension MarkdownTextViewContainer {
    @objc func applyImageStyle() {
        applyImageEdit()
    }

    @objc func insertImageFileReference() {
        guard isActiveEditor else {
            return
        }

        _ = insertSelectedImageFileReference()
    }

    @objc func applyHardLineBreakStyle() {
        guard isActiveEditor else {
            return
        }

        _ = applyHardLineBreakEdit()
    }

    @objc func applyFootnoteStyle() {
        guard isActiveEditor, allowsFormat(.footnote),
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownFootnoteEdit.edit(
                  text: textView.string,
                  selectedRange: selectedRange
              ) else {
            return
        }

        applyStructuredReplacements(
            edit.replacements,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            actionName: "Footnote"
        )
    }

    @objc func insertTableScaffold() {
        guard isActiveEditor, allowsFormat(.table),
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.tableInsertionEdit(
                  text: textView.string, selectedRange: selectedRange,
                  header: ["Header 1", "Header 2", "Header 3"], rows: [["Cell", "Cell", "Cell"]]
              ) else {
            return
        }

        // The caret lands just before the table. The grid is drawn as one
        // object, so editing starts in the opened cell below, not by selecting
        // concealed source. The action name also keeps typing in the first cell
        // out of this undo step.
        apply(edit, actionName: "Insert Table")
        // Render synchronously so the grid glyph exists, then open the first cell
        // with its placeholder selected so the user can type the header at once.
        applyMarkdownRendering(preservingSelection: true)
        textView.openTableCellEditor(
            carrierLocation: edit.selectedRangeAfterEdit.location, displayRow: 0, displayColumn: 0, selectAll: true
        )
    }

    private func applyImageEdit() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange() else {
            return
        }

        if insertImageReferenceFromPasteboard() {
            return
        }

        guard let edit = MarkdownInlineEditor.imageEdit(
            text: textView.string,
            selectedRange: selectedRange
        ) else {
            return
        }

        apply(edit, actionName: "Image")
    }
}

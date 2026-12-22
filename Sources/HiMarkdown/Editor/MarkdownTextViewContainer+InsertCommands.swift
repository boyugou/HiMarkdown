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
              let selectedRange = singleSelectedRange() else {
            return
        }

        let newline = MarkdownBlockEditor.lineEndingBeforeInsertion(
            in: textView.string as NSString,
            insertionLocation: selectedRange.location
        ) ?? "\n"
        let insertionPoint = selectedRange.location
        // Start the table on its own line: if the caret isn't at the start of a
        // line, prepend a break so the scaffold doesn't glue onto preceding text
        // (which would fold the header row into that paragraph).
        let source = textView.string as NSString
        let atLineStart = insertionPoint == 0 || {
            let previous = source.character(at: insertionPoint - 1)
            return previous == 0x0A || previous == 0x0D
        }()
        let prefix = atLineStart ? "" : newline
        let scaffold = prefix + [
            "| Header 1 | Header 2 | Header 3 |",
            "| -------- | -------- | -------- |",
            "| Cell     | Cell     | Cell     |",
            "",
        ].joined(separator: newline)
        let headerLocation = insertionPoint + (prefix as NSString).length
        apply(
            replacementString: scaffold,
            replacementRange: selectedRange,
            // Land the caret just before the table; the grid is frozen-presentation
            // so the inserted scaffold immediately renders as an image. Editing
            // starts in the opened cell below, not by selecting concealed source.
            selectedRangeAfterEdit: NSRange(location: insertionPoint, length: 0),
            // Name the undo step (so the menu reads "Undo Insert Table") and break
            // undo coalescing, so typing into the first cell does not merge into
            // the table-insertion undo group — otherwise one Cmd-Z would remove
            // the whole table instead of the typed text.
            actionName: "Insert Table"
        )
        // Render synchronously so the grid glyph exists, then open the first cell
        // with its placeholder selected so the user can type the header at once.
        applyMarkdownRendering(preservingSelection: true)
        textView.openTableCellEditor(carrierLocation: headerLocation, displayRow: 0, displayColumn: 0, selectAll: true)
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

import AppKit

/// Keeps the code of a list item that starts with a fence in its item (`MarkdownListItemCode`).
extension MarkdownTextViewContainer {
    /// Writes the indentation that text typed at the selection needs to be code.
    func indentListItemCode(forTyping text: Any) {
        let typed = text as? String ?? (text as? NSAttributedString)?.string ?? ""
        guard editsListItemCode, let selection = singleSelectedRange(),
              let indentation = MarkdownListItemCode.missingIndentation(
                  before: selection, typing: typed, in: textView.string as NSString
              ) else { return }
        apply(MarkdownBlockEdit(
            replacementRange: NSRange(location: selection.location, length: 0),
            replacementString: indentation,
            selectedRangeAfterEdit: NSRange(
                location: selection.location + indentation.utf16.count, length: selection.length
            )
        ))
    }

    /// Deletes in place of the text view where its own deletion would move code out of the item.
    func deleteListItemCode(in range: NSRange, actionName: String? = nil) -> Bool {
        guard editsListItemCode, let selection = singleSelectedRange(),
              let edit = MarkdownListItemCode.deletionEdit(
                  of: range,
                  caret: selection.length > 0 ? NSMaxRange(range) : selection.location,
                  in: textView.string as NSString
              ) else { return false }
        apply(edit, actionName: actionName)
        return true
    }

    private var editsListItemCode: Bool {
        !isApplyingStructuredEdit && textView.isEditable && !textView.hasMarkedText() && !sourceCodeMode
            && !textView.isPerformingDrop
            && textView.undoManager?.isUndoing != true && textView.undoManager?.isRedoing != true
    }
}

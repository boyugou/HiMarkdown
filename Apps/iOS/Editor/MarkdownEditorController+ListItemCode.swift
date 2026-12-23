import EditorKit
import UIKit

/// Keeps the code of a list item that starts with a fence in its item (`MarkdownListItemCode`).
extension MarkdownEditorController {
    /// Writes typed text with the indentation that it needs to be code.
    func typeListItemCode(_ text: String, over range: NSRange) -> Bool {
        guard let indentation = MarkdownListItemCode.missingIndentation(
            before: range, typing: text, in: textView.textStorage.string as NSString
        ) else { return false }
        let written = indentation + text
        apply(
            replacementRange: range,
            replacementString: written,
            selectedAfter: NSRange(location: range.location + written.utf16.count, length: 0)
        )
        return true
    }

    /// Writes the missing indentation before an input method starts to compose at the caret.
    func indentListItemCodeForComposition() {
        let selection = textView.selectedRange
        guard textView.markedTextRange == nil, let indentation = MarkdownListItemCode.missingIndentation(
            before: selection, typing: "x", in: textView.textStorage.string as NSString
        ) else { return }
        apply(
            replacementRange: NSRange(location: selection.location, length: 0),
            replacementString: indentation,
            selectedAfter: NSRange(
                location: selection.location + indentation.utf16.count, length: selection.length
            )
        )
    }

    /// Deletes in place of the text view where its own deletion would move code out of the item.
    func deleteListItemCode(in range: NSRange) -> Bool {
        let selection = textView.selectedRange
        guard let edit = MarkdownListItemCode.deletionEdit(
            of: range,
            caret: selection.length > 0 ? NSMaxRange(range) : selection.location,
            in: textView.textStorage.string as NSString
        ) else { return false }
        apply(edit)
        return true
    }
}

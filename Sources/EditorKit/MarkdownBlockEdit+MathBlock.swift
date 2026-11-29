import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// Inserts a display-math block (`$$` fenced) around the selection or, when
    /// the selection is empty, an empty math block with the caret on the inner
    /// line. Mirrors `fencedCodeEdit` but uses the `$$` fence for LaTeX display
    /// math; pairs with the inline-math wrap exposed via `MarkdownInlineStyle`.
    static func mathBlockEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        if selectedRange.length == 0 {
            let newline = lineEndingBeforeInsertion(in: source, insertionLocation: selectedRange.location) ?? "\n"
            let prefix = selectedRange.location == 0 ? "" : newline
            let replacement = "\(prefix)$$\(newline)\(newline)$$"
            let cursorLocation = selectedRange.location
                + (prefix as NSString).length
                + ("$$" as NSString).length
                + (newline as NSString).length

            return MarkdownBlockEdit(
                replacementRange: selectedRange,
                replacementString: replacement,
                selectedRangeAfterEdit: NSRange(location: cursorLocation, length: 0)
            )
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let selectedText = source.substring(with: affectedRange)
        let newline = inferredNewline(in: source, lineRange: affectedRange, insertionLocation: selectedRange.location)
        let content = MarkdownLineEndingInference.removingTrailingLineEnding(from: selectedText)
        let replacement = "$$\(newline)\(content)\(newline)$$"

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: affectedRange.location + ("$$" as NSString).length + (newline as NSString).length,
                length: (content as NSString).length
            )
        )
    }
}

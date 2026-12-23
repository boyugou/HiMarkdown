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
            return insertionEdit(in: source, selectedRange: selectedRange) { newline in
                ("$$\(newline)\(newline)$$", ("$$" + newline).utf16.count)
            }
        }

        let lines = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedRange = lineContentRange(in: source, lineRange: lines)
        let content = source.substring(with: affectedRange)
        let newline = inferredNewline(in: source, lineRange: lines, insertionLocation: selectedRange.location)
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

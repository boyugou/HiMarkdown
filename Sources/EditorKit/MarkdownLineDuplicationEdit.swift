import Foundation
import MarkdownCore

public enum MarkdownLineDuplicationEdit {
    public static func edit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard source.length > 0,
              MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let lineRange = source.lineRange(for: selectedRange)
        let lineText = source.substring(with: lineRange)
        let selectionOffset = selectedRange.location - lineRange.location
        let lineHasTrailingNewline = MarkdownLineEndingInference.hasTrailingLineEnding(lineText)
        let separator = lineHasTrailingNewline
            ? ""
            : MarkdownLineEndingInference.lineBreak(before: lineRange.location, in: source) ?? "\n"
        let replacement = lineHasTrailingNewline ? lineText : separator + lineText
        let duplicatedLineLocation = lineRange.upperBound + (separator as NSString).length

        return MarkdownBlockEdit(
            replacementRange: NSRange(location: lineRange.upperBound, length: 0),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: duplicatedLineLocation + selectionOffset,
                length: selectedRange.length
            )
        )
    }
}

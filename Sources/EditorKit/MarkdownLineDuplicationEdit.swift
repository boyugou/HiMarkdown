import Foundation
import MarkdownCore

public enum MarkdownLineDuplicationEdit {
    public static func edit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard source.length > 0,
              MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let lineRange = duplicatedLineRange(for: selectedRange, in: source)
        let lineText = source.substring(with: lineRange)
        let selectionOffset = selectedRange.location - lineRange.location
        let lineHasTrailingNewline = MarkdownLineEndingInference.hasTrailingLineEnding(lineText)
        let separator = lineHasTrailingNewline
            ? ""
            : MarkdownLineEndingInference.lineEndingBeforeInsertion(
                in: source,
                insertionLocation: lineRange.location
            ) ?? "\n"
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

    private static func duplicatedLineRange(for selectedRange: NSRange, in source: NSString) -> NSRange {
        let startLocation = min(selectedRange.location, source.length - 1)
        guard selectedRange.length > 0 else {
            return source.lineRange(for: NSRange(location: startLocation, length: 0))
        }

        let rawEndLocation = selectedRange.location + selectedRange.length
        let endLocation = max(startLocation, min(rawEndLocation - 1, source.length - 1))
        let startLine = source.lineRange(for: NSRange(location: startLocation, length: 0))
        let endLine = source.lineRange(for: NSRange(location: endLocation, length: 0))
        return NSRange(
            location: startLine.location,
            length: endLine.location + endLine.length - startLine.location
        )
    }
}

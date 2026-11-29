import Foundation
import MarkdownCore

public enum MarkdownLineDeletionEdit {
    public static func edit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard source.length > 0,
              MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let touchedRange = touchedLineRange(for: selectedRange, in: source)
        let deletionRange = deletionRange(for: touchedRange, in: source)
        let selectionLocation = selectedRangeAfterDeletion(
            selectedRange: selectedRange,
            touchedRange: touchedRange,
            deletionRange: deletionRange,
            sourceLength: source.length
        )

        return MarkdownBlockEdit(
            replacementRange: deletionRange,
            replacementString: "",
            selectedRangeAfterEdit: NSRange(location: selectionLocation, length: 0)
        )
    }

    private static func touchedLineRange(for selectedRange: NSRange, in source: NSString) -> NSRange {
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
            length: endLine.upperBound - startLine.location
        )
    }

    private static func selectedRangeAfterDeletion(
        selectedRange: NSRange,
        touchedRange: NSRange,
        deletionRange: NSRange,
        sourceLength: Int
    ) -> Int {
        let editedLength = sourceLength - deletionRange.length
        guard selectedRange.length == 0,
              deletionRange == touchedRange,
              touchedRange.upperBound < sourceLength else {
            return min(deletionRange.location, editedLength)
        }

        let selectionOffset = selectedRange.location - touchedRange.location
        return min(deletionRange.location + selectionOffset, editedLength)
    }

    private static func deletionRange(for touchedRange: NSRange, in source: NSString) -> NSRange {
        guard touchedRange.upperBound == source.length,
              touchedRange.location > 0 else {
            return touchedRange
        }

        let previousLineEnding = previousLineEndingRange(before: touchedRange.location, in: source)
        return NSRange(
            location: previousLineEnding.location,
            length: touchedRange.upperBound - previousLineEnding.location
        )
    }

    private static func previousLineEndingRange(before location: Int, in source: NSString) -> NSRange {
        let previous = source.character(at: location - 1)
        if previous == 10, location > 1, source.character(at: location - 2) == 13 {
            return NSRange(location: location - 2, length: 2)
        }
        return NSRange(location: location - 1, length: 1)
    }
}

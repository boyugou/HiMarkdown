import Foundation
import MarkdownCore
import MarkdownRender

public enum MarkdownLineDeletionEdit {
    public static func edit(
        text: String,
        selectedRange: NSRange,
        preservesOrderedItemOffset: Bool = false
    ) -> MarkdownBlockEdit? {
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
            source: source,
            preservesOrderedItemOffset: preservesOrderedItemOffset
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
        source: NSString,
        preservesOrderedItemOffset: Bool
    ) -> Int {
        let editedLength = source.length - deletionRange.length
        guard selectedRange.length == 0,
              deletionRange == touchedRange,
              touchedRange.upperBound < source.length else {
            return min(deletionRange.location, editedLength)
        }

        let nextLine = source.lineRange(for: NSRange(location: touchedRange.upperBound, length: 0))
        let nextContent = MarkdownBlockEditor.lineContentRange(in: source, lineRange: nextLine)
        var destination = nextLine.location + selectedRange.location - touchedRange.location
        if preservesOrderedItemOffset,
           let originalStart = orderedContentStart(in: source, line: touchedRange),
           let nextStart = orderedContentStart(in: source, line: nextLine),
           selectedRange.location >= originalStart {
            destination = nextStart + selectedRange.location - originalStart
        }
        // Keep the caret on the immediate next line. Its content can be shorter
        // than the old column or have a composed character spanning that column.
        if destination >= nextContent.upperBound {
            destination = nextContent.upperBound
        } else {
            destination = source.rangeOfComposedCharacterSequence(at: destination).location
        }
        return destination - deletionRange.length
    }

    private static func orderedContentStart(in source: NSString, line: NSRange) -> Int? {
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        let quote = MarkdownBlockquote.markerRun(atLineStart: content.location, in: source)
        let start = quote.range.upperBound
        let body = NSRange(location: start, length: content.upperBound - start)
        guard let marker = MarkdownListMarkerGeometry(in: source, line: body),
              marker.numberRange != nil, marker.hasSeparatingWhitespace else { return nil }
        return marker.prefixRange.upperBound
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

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

        let touchedRange = source.lineRange(for: selectedRange)
        let deletionRange = deletionRange(for: touchedRange, in: source)
        let selectionLocation = selectedRangeAfterDeletion(
            selectedRange: selectedRange,
            touchedRange: touchedRange,
            deletionRange: deletionRange,
            source: source,
            preservesOrderedItemOffset: preservesOrderedItemOffset
        )

        // A CR immediately followed by an LF represents one break, not
        // two. Keep the blank line below a cut in a mixed-ending file.
        let joinsBreaks = deletionRange.location > 0 && deletionRange.upperBound < source.length &&
            source.character(at: deletionRange.location - 1) == 13 && source
            .character(at: deletionRange.upperBound) == 10
        return MarkdownBlockEdit(
            replacementRange: deletionRange,
            replacementString: joinsBreaks ? "\r" : "",
            selectedRangeAfterEdit: NSRange(location: selectionLocation, length: 0)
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
        // A terminated line has a successor, even when that successor is
        // the empty final line. Only an unterminated last line borrows the
        // break immediately before it.
        guard touchedRange.upperBound == source.length,
              touchedRange.length == 0 || MarkdownLineEndingInference
                  .lineBreak(before: source.length, in: source) == nil,
              let previous = MarkdownLineEndingInference.lineBreak(before: touchedRange.location, in: source) else {
            return touchedRange
        }
        return NSRange(
            location: touchedRange.location - previous.utf16.count,
            length: touchedRange.length + previous.utf16.count
        )
    }
}

import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func continuationReturnEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        if let marker = MarkdownBlockMarkerParser.taskListMarker(in: currentLine) {
            return continuationReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                markerRange: marker.range,
                nextPrefix: marker.prefix,
                outdentEmpty: true
            )
        }

        if let marker = MarkdownBlockMarkerParser.definitionDescriptionMarker(in: currentLine) {
            return continuationReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                markerRange: marker.range,
                nextPrefix: marker.prefix,
                outdentEmpty: false
            )
        }

        if let marker = MarkdownBlockMarkerParser.unorderedListMarker(in: currentLine) {
            return continuationReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                markerRange: marker.range,
                nextPrefix: marker.prefix,
                outdentEmpty: true
            )
        }

        if let marker = MarkdownBlockMarkerParser.orderedListMarker(in: currentLine) {
            return continuationReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                markerRange: marker.range,
                nextPrefix: marker.nextPrefix,
                outdentEmpty: true
            )
        }

        if MarkdownBlockMarkerParser.blockquoteMarker(in: currentLine) != nil {
            return blockquoteContinuationReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                currentLine: currentLine
            )
        }

        return nil
    }

    private static func continuationReturnEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        markerRange: NSRange,
        nextPrefix: String,
        outdentEmpty: Bool
    ) -> MarkdownBlockEdit? {
        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        // `markerRange` is relative to the line's content start; make it absolute
        // so content detection works on lines other than the document's first.
        let markerEnd = lineRange.location + markerRange.location + markerRange.length

        // A caret at or inside the marker is not in the item's text: inserting
        // `newline + nextPrefix` at the caret would put the new marker BEFORE
        // the existing one (`\n- - foo`, or `-\n- foo` mid-marker). Declining
        // falls through to the default newline, which pushes the item down.
        guard selectedRange.location >= markerEnd else {
            return nil
        }
        let contentLength = max(0, lineRange.location + lineRange.length - markerEnd)
        let contentRange = NSRange(location: markerEnd, length: contentLength)
        let content = source.substring(with: contentRange).trimmingCharacters(in: .whitespacesAndNewlines)

        if content.isEmpty {
            let leadingWhitespaceLength = leadingHorizontalWhitespaceLength(in: source, lineRange: lineRange)
            if outdentEmpty, leadingWhitespaceLength > 0 {
                let removalLength = outdentRemovalLength(
                    in: source,
                    indentStart: lineRange.location,
                    indentLength: leadingWhitespaceLength
                )
                let cursor = markerEnd - removalLength
                return MarkdownBlockEdit(
                    replacementRange: NSRange(location: lineRange.location, length: removalLength),
                    replacementString: "",
                    selectedRangeAfterEdit: NSRange(location: cursor, length: 0)
                )
            }

            if outdentEmpty {
                return paragraphAfterRemovingMarker(in: source, lineRange: lineRange, markerLength: markerRange.length)
            }

            return MarkdownBlockEdit(
                replacementRange: NSRange(location: lineRange.location, length: markerRange.length),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: lineRange.location, length: 0)
            )
        }

        let consumedWhitespaceLength = followingHorizontalWhitespaceLengthToConsume(
            in: source,
            location: selectedRange.location,
            lineRange: lineRange
        )
        let replacementRange = NSRange(location: selectedRange.location, length: consumedWhitespaceLength)
        let replacement = newline + nextPrefix
        return MarkdownBlockEdit(
            replacementRange: replacementRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    /// A paragraph immediately after a list item or quote can be read as its
    /// lazy continuation. Keep a blank line at the boundary when exiting.
    internal static func paragraphAfterRemovingMarker(in source: NSString, lineRange: NSRange, markerLength: Int) -> MarkdownBlockEdit {
        var separator = ""
        if lineRange.location > 0 {
            let previous = source.lineRange(for: NSRange(location: lineRange.location - 1, length: 0))
            if !source.substring(with: previous).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                separator = inferredNewline(in: source, lineRange: previous, insertionLocation: lineRange.location)
            }
        }
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: lineRange.location, length: markerLength),
            replacementString: separator,
            selectedRangeAfterEdit: NSRange(location: lineRange.location + separator.utf16.count, length: 0)
        )
    }

    private static func leadingHorizontalWhitespaceLength(in source: NSString, lineRange: NSRange) -> Int {
        var length = 0
        let limit = lineRange.location + lineRange.length
        var index = lineRange.location
        while index < limit {
            let character = source.substring(with: NSRange(location: index, length: 1))
            if character == " " || character == "\t" {
                length += 1
                index += 1
            } else {
                break
            }
        }
        return length
    }

    private static func outdentRemovalLength(in source: NSString, indentStart: Int, indentLength: Int) -> Int {
        guard indentLength > 0 else {
            return 0
        }

        if indentLength >= 2,
           source.substring(with: NSRange(location: indentStart, length: 2)) == "  " {
            return 2
        }

        return 1
    }

    private static func followingHorizontalWhitespaceLengthToConsume(
        in source: NSString,
        location: Int,
        lineRange: NSRange
    ) -> Int {
        guard location < lineRange.location + lineRange.length,
              location < source.length else {
            return 0
        }

        let character = source.substring(with: NSRange(location: location, length: 1))
        return character == " " || character == "\t" ? 1 : 0
    }
}

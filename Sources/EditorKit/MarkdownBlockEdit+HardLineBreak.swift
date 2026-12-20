import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func hardLineBreakEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let currentLine = source.substring(with: lineContentRange(in: source, lineRange: lineRange))
        // Inside a fence/math block the edit must never come back nil: nil falls
        // through to `NSTextView.insertLineBreak`, which inserts U+2028 (LINE
        // SEPARATOR) — an invisible non-newline character written into the
        // Markdown source. When the content-return helper declines (unindented
        // line, selection spanning past the line), insert a verbatim newline.
        if isInsideOpenFence(source: source, before: selectedRange.location) {
            guard NSMaxRange(selectedRange) <= NSMaxRange(lineRange) else {
                return plainNewlineEdit(source: source, selectedRange: selectedRange, lineRange: lineRange)
            }

            return fencedCodeContentReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                currentLine: currentLine
            ) ?? plainNewlineEdit(source: source, selectedRange: selectedRange, lineRange: lineRange)
        }

        if isInsideOpenMathBlock(source: source, before: selectedRange.location) {
            guard NSMaxRange(selectedRange) <= NSMaxRange(lineRange) else {
                return plainNewlineEdit(source: source, selectedRange: selectedRange, lineRange: lineRange)
            }

            return mathBlockContentReturnEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange,
                currentLine: currentLine
            ) ?? plainNewlineEdit(source: source, selectedRange: selectedRange, lineRange: lineRange)
        }

        let newline = inferredNewline(
            in: source,
            lineRange: lineRange,
            insertionLocation: selectedRange.location
        )
        let replacement = "  " + newline + hardLineBreakContinuationPrefix(for: currentLine)

        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    private static func plainNewlineEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange
    ) -> MarkdownBlockEdit {
        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: newline,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (newline as NSString).length,
                length: 0
            )
        )
    }

    static func hardLineBreakBackwardDeletionEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard selectedRange.length == 0,
              isValidSelectionRange(selectedRange, in: source),
              selectedRange.location > 0 else {
            return nil
        }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        guard lineRange.location > 0 else {
            return nil
        }

        let currentLineContentRange = lineContentRange(in: source, lineRange: lineRange)
        let previousLineRange = source.lineRange(for: NSRange(location: lineRange.location - 1, length: 0))
        let previousLineContentRange = lineContentRange(in: source, lineRange: previousLineRange)
        guard previousLineContentRange.length >= 2 else {
            return nil
        }

        let hardBreakSpacesRange = NSRange(
            location: previousLineContentRange.location + previousLineContentRange.length - 2,
            length: 2
        )
        guard source.substring(with: hardBreakSpacesRange) == "  " else {
            return nil
        }

        let previousLine = source.substring(with: previousLineContentRange)
        let continuationPrefix = hardLineBreakContinuationPrefix(for: previousLine)
        let continuationPrefixLength = (continuationPrefix as NSString).length
        guard selectedRange.location == currentLineContentRange.location + continuationPrefixLength,
              currentLineContentRange.length >= continuationPrefixLength,
              source.substring(with: NSRange(
                  location: currentLineContentRange.location,
                  length: continuationPrefixLength
              )) == continuationPrefix else {
            return nil
        }

        return MarkdownBlockEdit(
            replacementRange: NSRange(
                location: hardBreakSpacesRange.location,
                length: selectedRange.location - hardBreakSpacesRange.location
            ),
            replacementString: "",
            selectedRangeAfterEdit: NSRange(location: hardBreakSpacesRange.location, length: 0)
        )
    }

    static func hardLineBreakContinuationPrefix(for line: String) -> String {
        if let marker = MarkdownBlockMarkerParser.taskListMarker(in: line) {
            return String(repeating: " ", count: marker.range.length)
        }

        if let marker = MarkdownBlockMarkerParser.unorderedListMarker(in: line) {
            return String(repeating: " ", count: marker.range.length)
        }

        if let marker = MarkdownBlockMarkerParser.orderedListMarker(in: line) {
            return String(repeating: " ", count: marker.range.length)
        }

        if let marker = MarkdownBlockMarkerParser.blockquoteMarker(in: line) {
            return marker.prefix
        }

        return ""
    }
}

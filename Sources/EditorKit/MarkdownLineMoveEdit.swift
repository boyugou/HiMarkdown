import Foundation
import MarkdownCore

public enum MarkdownLineMoveDirection {
    case up
    case down
}

public enum MarkdownLineMoveEdit {
    public static func edit(
        text: String,
        selectedRange: NSRange,
        direction: MarkdownLineMoveDirection
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard source.length > 0,
              MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let blockRange = touchedLineRange(for: selectedRange, in: source)
        let blockText = source.substring(with: blockRange)
        let selectionOffset = selectedRange.location - blockRange.location
        var blockLineStarts: [Int] = []
        var lineStart = blockRange.location
        while lineStart < blockRange.upperBound {
            blockLineStarts.append(lineStart)
            lineStart = source.lineRange(for: NSRange(location: lineStart, length: 0)).upperBound
        }

        switch direction {
        case .up:
            guard blockRange.location > 0 else { return nil }
            let previousLineRange = source.lineRange(for: NSRange(location: blockRange.location - 1, length: 0))
            let previousLineText = source.substring(with: previousLineRange)
            let replacementString: String
            let movedSelectionLocation: Int
            let previousLineDestination: Int
            if MarkdownLineEndingInference.hasTrailingLineEnding(blockText) {
                replacementString = blockText + previousLineText
                movedSelectionLocation = selectedRange.location - previousLineRange.length
                previousLineDestination = previousLineRange.location + blockRange.length
            } else {
                // The block is the terminator-less last line. A naive
                // `blockText + previousLineText` would merge them onto one line,
                // so insert the previous line's ending between the swapped lines
                // and drop it from the now-last previous line — keeping the
                // document single-spaced and unterminated as it was.
                let separator = MarkdownLineEndingInference.lineEndingBeforeInsertion(
                    in: source, insertionLocation: blockRange.location
                ) ?? "\n"
                let previousWithoutNewline = MarkdownLineEndingInference
                    .removingTrailingLineEnding(from: previousLineText)
                replacementString = blockText + separator + previousWithoutNewline
                movedSelectionLocation = previousLineRange.location + selectionOffset
                previousLineDestination = previousLineRange.location + blockRange.length + separator.utf16.count
            }
            return MarkdownBlockEdit(
                replacementRange: NSRange(
                    location: previousLineRange.location,
                    length: previousLineRange.length + blockRange.length
                ),
                replacementString: replacementString,
                selectedRangeAfterEdit: NSRange(
                    location: movedSelectionLocation,
                    length: selectedRange.length
                ),
                sourceLineOrigins: lineOrigins(
                    blockLineStarts, shift: previousLineRange.location - blockRange.location,
                    adjacentStart: previousLineRange.location, adjacentDestination: previousLineDestination
                )
            )

        case .down:
            guard blockRange.upperBound < source.length else { return nil }
            let nextLineRange = source.lineRange(for: NSRange(location: blockRange.upperBound, length: 0))
            let nextLineText = source.substring(with: nextLineRange)
            let nextLineHasTrailingNewline = MarkdownLineEndingInference.hasTrailingLineEnding(nextLineText)
            let separator = nextLineHasTrailingNewline
                ? ""
                : MarkdownLineEndingInference.lineEndingBeforeInsertion(
                    in: source,
                    insertionLocation: nextLineRange.location
                ) ?? "\n"
            let movedBlockText = nextLineHasTrailingNewline
                ? blockText
                : MarkdownLineEndingInference.removingTrailingLineEnding(from: blockText)
            let replacementRange = NSRange(
                location: blockRange.location,
                length: blockRange.length + nextLineRange.length
            )
            let replacementString = nextLineText + separator + movedBlockText
            let movedSelectionLocation = blockRange.location + nextLineRange.length + (separator as NSString)
                .length + selectionOffset
            // When the moved block drops its trailing newline (target was the
            // terminator-less last line), the new document is shorter; a selection
            // that had covered that newline would otherwise run past the new end.
            let newDocumentLength = source.length - replacementRange.length + (replacementString as NSString).length
            let clampedLength = min(selectedRange.length, max(0, newDocumentLength - movedSelectionLocation))
            return MarkdownBlockEdit(
                replacementRange: replacementRange,
                replacementString: replacementString,
                selectedRangeAfterEdit: NSRange(
                    location: movedSelectionLocation,
                    length: clampedLength
                ),
                sourceLineOrigins: lineOrigins(
                    blockLineStarts, shift: nextLineRange.length + separator.utf16.count,
                    adjacentStart: nextLineRange.location, adjacentDestination: blockRange.location
                )
            )
        }
    }

    private static func lineOrigins(
        _ starts: [Int],
        shift: Int,
        adjacentStart: Int,
        adjacentDestination: Int
    ) -> [Int: Int] {
        var origins = [adjacentDestination: adjacentStart]
        for start in starts { origins[start + shift] = start }
        return origins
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
}

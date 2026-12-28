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
        let blockLineStarts = lineStarts(of: blockRange, in: source)

        switch direction {
        case .up:
            guard blockRange.location > 0 else { return nil }
            let previousLineRange = neighbor(at: blockRange.location - 1, of: blockRange, in: source)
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
                    adjacentStarts: lineStarts(of: previousLineRange, in: source),
                    adjacentShift: previousLineDestination - previousLineRange.location
                )
            )

        case .down:
            guard blockRange.upperBound < source.length else { return nil }
            let nextLineRange = neighbor(at: blockRange.upperBound, of: blockRange, in: source)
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
                    adjacentStarts: lineStarts(of: nextLineRange, in: source),
                    adjacentShift: blockRange.location - nextLineRange.location
                )
            )
        }
    }

    /// The line to change places with. A list item that starts with code moves as a whole: a line
    /// between its fences would end the item there, and leave a fence that opens a new block.
    private static func neighbor(at location: Int, of moved: NSRange, in source: NSString) -> NSRange {
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let isAbove = line.location < moved.location
        guard MarkdownListMarkerGeometry.leadingIndent(in: source, line: line).column >= 2
            || MarkdownCodeFence(startingItemOn: line, in: source) != nil,
            let fence = MarkdownFenceScanner.openFence(in: source, before: isAbove ? line.location : line.upperBound),
            fence.endsWithItem, isAbove || fence.location >= line.location else { return line }
        let start = source.lineRange(for: NSRange(location: fence.location, length: 0))
        guard MarkdownCodeFence(startingItemOn: start, in: source)?.location == fence.location else { return line }

        var end = start.upperBound
        while end < source.length {
            let next = source.lineRange(for: NSRange(location: end, length: 0))
            let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: next)
            let isBlank = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content).length == content.length
            if !isBlank, fence.isOutsideItem(content, in: source) { break }
            end = next.upperBound
            if !isBlank, fence.isClosed(by: content, in: source) { break }
        }
        let item = NSRange(location: start.location, length: end - start.location)
        // The moved line can be a line of this code.
        return NSIntersectionRange(item, moved).length > 0 || (isAbove && item.upperBound != moved.location)
            ? line
            : item
    }

    private static func lineStarts(of range: NSRange, in source: NSString) -> [Int] {
        var starts: [Int] = []
        var start = range.location
        while start < range.upperBound {
            starts.append(start)
            start = source.lineRange(for: NSRange(location: start, length: 0)).upperBound
        }
        return starts
    }

    private static func lineOrigins(
        _ starts: [Int], shift: Int, adjacentStarts: [Int], adjacentShift: Int
    ) -> [Int: Int] {
        var origins: [Int: Int] = [:]
        for start in adjacentStarts { origins[start + adjacentShift] = start }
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

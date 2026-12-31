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
        direction: MarkdownLineMoveDirection,
        renderedBlock: (NSRange) -> NSRange? = { _ in nil }
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard source.length > 0,
              MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let moved = source.lineRange(for: selectedRange)
        let above: NSRange
        let below: NSRange
        switch direction {
        case .up:
            guard moved.location > 0 else { return nil }
            above = neighbor(at: moved.location - 1, of: moved, in: source, renderedBlock: renderedBlock)
            below = moved
        case .down:
            guard moved.upperBound < source.length || (moved.length > 0 &&
                MarkdownLineEndingInference.lineBreak(before: moved.upperBound, in: source) != nil)
            else { return nil }
            above = moved
            below = neighbor(at: moved.upperBound, of: moved, in: source, renderedBlock: renderedBlock)
        }

        return swap(above: above, below: below, selection: selectedRange, direction: direction, in: source)
    }

    private static func swap(
        above: NSRange, below: NSRange, selection: NSRange, direction: MarkdownLineMoveDirection, in source: NSString
    ) -> MarkdownBlockEdit? {
        guard above.upperBound == below.location,
              let separator = MarkdownLineEndingInference.lineBreak(before: below.location, in: source)
        else { return nil }
        let upper = source.substring(with: above)
        let lower = source.substring(with: below)
        // An unterminated last line borrows the previous break for the swap.
        // This also handles the empty line after the final Return.
        let terminated = MarkdownLineEndingInference.hasTrailingLineEnding(lower)
        let first = terminated ? lower : lower + separator
        let second = terminated ? upper : MarkdownLineEndingInference.removingTrailingLineEnding(from: upper)

        // Moving a blank line next to a CR can silently fuse two breaks into
        // one CRLF. Extend the break inside the edit and map the caret past it.
        let leading = above.location > 0 && source.character(at: above.location - 1) == 13 &&
            first.utf16.first == 10 ? "\r" : ""
        let middle = first.utf16.last == 13 && second.utf16.first == 10 ? "\n" : ""
        let trailing = below.upperBound < source.length && source.character(at: below.upperBound) == 10 &&
            second.utf16.last == 13 ? "\n" : ""
        let replacement = leading + first + middle + second + trailing
        let secondStart = above.location + leading.utf16.count + first.utf16.count + middle.utf16.count

        func moveUp(_ position: Int) -> Int {
            if position == below.location { return above.location }
            let extra = position == below.upperBound && terminated ? middle.utf16.count : 0
            return above.location + leading.utf16.count + (position - below.location) + extra
        }
        func moveDown(_ position: Int) -> Int {
            if position == above.upperBound { return above.location + replacement.utf16.count }
            return secondStart + (position - above.location)
        }
        var origins: [Int: Int] = [:]
        for start in lineStarts(of: below, in: source) { origins[moveUp(start)] = start }
        for start in lineStarts(of: above, in: source) { origins[moveDown(start)] = start }
        let move = direction == .up ? moveUp : moveDown
        let start = move(selection.location)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: above.location, length: below.upperBound - above.location),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: start, length: move(selection.upperBound) - start),
            sourceLineOrigins: origins
        )
    }

    /// The line to change places with. A list item that starts with code moves as a whole: a line
    /// between its fences would end the item there, and leave a fence that opens a new block.
    private static func neighbor(
        at location: Int, of moved: NSRange, in source: NSString,
        renderedBlock: (NSRange) -> NSRange?
    ) -> NSRange {
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        guard line.length > 0 else { return line }
        if let block = renderedBlock(line), MarkdownSelectionRangeValidator.isValid(block, in: source),
           NSIntersectionRange(block, line) == line { return block }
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
        if range.length == 0 { return [range.location] }
        var starts: [Int] = []
        var start = range.location
        while start < range.upperBound {
            starts.append(start)
            start = source.lineRange(for: NSRange(location: start, length: 0)).upperBound
        }
        return starts
    }
}

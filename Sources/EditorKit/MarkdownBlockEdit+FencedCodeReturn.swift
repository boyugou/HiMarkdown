import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// A writer can type the closing fence without seeing the one Return supplied.
    /// Reuse the parsed closer, including its original indentation and length.
    static func codeFenceClosingEdit(
        text: String, selectedRange: NSRange, marker: String, document: () -> ParsedMarkdown
    ) -> MarkdownBlockEdit? {
        guard marker == "`" || marker == "~", selectedRange.length == 0, selectedRange.location >= 2,
              let unit = marker.utf16.first else { return nil }
        let source = text as NSString
        let caret = selectedRange.location
        guard caret < source.length, source.character(at: caret - 1) == unit,
              source.character(at: caret - 2) == unit,
              source.character(at: caret) == 0x0A || source.character(at: caret) == 0x0D else { return nil }
        let line = source.lineRange(for: selectedRange)
        let partial = lineContentRange(in: source, lineRange: line)
        guard NSMaxRange(partial) == caret, NSMaxRange(line) < source.length,
              let block = document().blocks.first(where: { block in
                  guard case .fencedCodeBlock = block.kind else { return false }
                  return NSMaxRange(block.contentRange) == caret
                      && block.trailingMarkupRange?.location == NSMaxRange(line)
              }),
              let closing = block.trailingMarkupRange,
              let fence = MarkdownCodeFence(opening: block, in: source) else { return nil }
        let typed = (source.substring(with: partial) + marker) as NSString
        let candidate = NSRange(location: 0, length: typed.length)
        guard !fence.isOutsideItem(candidate, in: typed), fence.isClosed(by: candidate, in: typed) else { return nil }

        let closingLine = source.lineRange(for: closing)
        let after = NSMaxRange(closingLine)
        let newline = inferredNewline(in: source, lineRange: closingLine, insertionLocation: NSMaxRange(closing))
        let item = nextItemMarker(after: fence, closedOn: closingLine, in: source)
        let replacement = source.substring(with: closing) + newline + (item ?? "")
        // Reuse an empty following line. If another block follows immediately,
        // leave its own line break intact and put the insertion point before it.
        let reuseBreak = item == nil && after > NSMaxRange(closing)
            && (after == source.length || source.character(at: after) == 0x0A || source.character(at: after) == 0x0D)
        let end = reuseBreak ? after : NSMaxRange(closing)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: line.location, length: end - line.location),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: line.location + replacement.utf16.count, length: 0)
        )
    }

    /// Return in the places where it adds or leaves the closing fence: behind an opening fence that
    /// has none, on an empty last line of code, and behind the code that a list item starts with.
    static func fencedCodeExitEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        if let scaffold = fencedCodeScaffoldEdit(source: source, selectedRange: selectedRange, lineRange: lineRange) {
            return scaffold
        }
        let content = lineContentRange(in: source, lineRange: lineRange)
        guard selectedRange.location <= NSMaxRange(lineRange),
              currentLine.allSatisfy({ [" ", "\t", "`", "~"].contains($0) }),
              let fence = MarkdownFenceScanner.openFence(in: source, before: lineRange.location) else { return nil }

        guard currentLine.allSatisfy({ $0 == " " || $0 == "\t" }) else {
            // The caret behind the closing fence is at the end of the item.
            guard selectedRange.location == NSMaxRange(content), fence.isClosed(by: content, in: source),
                  let marker = nextItemMarker(after: fence, closedOn: lineRange, in: source) else { return nil }
            return inserting(
                inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location) + marker,
                at: selectedRange.location
            )
        }

        if let closingLine = nextNonBlankLineRange(in: source, startingAt: NSMaxRange(lineRange)) {
            let closing = lineContentRange(in: source, lineRange: closingLine)
            if !fence.isOutsideItem(closing, in: source) {
                guard fence.isClosed(by: closing, in: source) else { return nil }
                return exitEdit(from: fence, closedOn: closingLine, in: source, line: lineRange)
            }
        }
        return unclosedFenceExitEdit(from: fence, in: source, line: lineRange)
    }

    /// Return within code. The new line is indented like the line of the caret, and at least as far
    /// as the list item that holds the code.
    static func fencedCodeContentReturnEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        fence: MarkdownCodeFence
    ) -> MarkdownBlockEdit? {
        let beforeCaret = NSRange(location: lineRange.location, length: selectedRange.location - lineRange.location)
        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        var replacement = newline
        if NSMaxRange(selectedRange) <= NSMaxRange(lineRange) {
            replacement += fence.location >= lineRange.location
                ? codeIndentation(of: fence, in: source)
                : source.substring(with: NSRange(
                    location: lineRange.location,
                    length: MarkdownListMarkerGeometry.leadingIndent(in: source, line: beforeCaret).length
                ))
        }
        if fence.endsWithItem {
            replacement = MarkdownListItemCode.pasted(replacement, over: selectedRange, in: source) ?? replacement
        }
        guard replacement != newline else { return nil }
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: selectedRange.location + replacement.utf16.count, length: 0)
        )
    }

    /// The fence of the code that a caret at `location` is in. Return must not continue a list or
    /// quote marker there: it is text of the code.
    static func openFence(in source: NSString, around location: Int) -> MarkdownCodeFence? {
        MarkdownFenceScanner.openFence(in: source, before: location).flatMap { $0.location < location ? $0 : nil }
    }

    static func isInsideOpenFence(source: NSString, before limit: Int) -> Bool {
        openFence(in: source, around: limit) != nil
    }

    private static func fencedCodeScaffoldEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange
    ) -> MarkdownBlockEdit? {
        // A block that is closed already needs no second closing fence. It would end the block early
        // and turn the old one into an opening fence for the rest of the document.
        let end = NSMaxRange(lineContentRange(in: source, lineRange: lineRange))
        guard selectedRange.length == 0, selectedRange.location == end, end > lineRange.location,
              let fence = MarkdownFenceScanner.openFence(in: source, before: end),
              fence.location >= lineRange.location,
              !fence.isClosed(in: source, below: NSMaxRange(lineRange)) else { return nil }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        let codeLine = newline + codeIndentation(of: fence, in: source)
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: codeLine + codeLine + fence.text,
            selectedRangeAfterEdit: NSRange(location: selectedRange.location + codeLine.utf16.count, length: 0)
        )
    }

    /// What stands before the fence, as white space.
    static func codeIndentation(of fence: MarkdownCodeFence, in source: NSString) -> String {
        let start = source.lineRange(for: NSRange(location: fence.location, length: 0)).location
        let prefix = source.substring(with: NSRange(location: start, length: fence.location - start))
        return prefix.allSatisfy { $0 == " " || $0 == "\t" }
            ? prefix
            : String(repeating: " ", count: fence.itemColumn)
    }

    private static func exitEdit(
        from fence: MarkdownCodeFence, closedOn closingLine: NSRange, in source: NSString, line: NSRange
    ) -> MarkdownBlockEdit {
        let closingEnd = NSMaxRange(lineContentRange(in: source, lineRange: closingLine))
        let newline = inferredNewline(in: source, lineRange: line, insertionLocation: line.location)
        if let marker = nextItemMarker(after: fence, closedOn: closingLine, in: source) {
            return inserting(newline + marker, at: closingEnd)
        }
        return NSMaxRange(closingLine) > closingEnd
            ? inserting("", at: NSMaxRange(closingLine))
            : inserting(newline, at: closingEnd)
    }

    private static func unclosedFenceExitEdit(
        from fence: MarkdownCodeFence, in source: NSString, line: NSRange
    ) -> MarkdownBlockEdit {
        let newline = inferredNewline(in: source, lineRange: line, insertionLocation: line.location)
        let hasLineBreak = NSMaxRange(lineContentRange(in: source, lineRange: line)) < NSMaxRange(line)
        // The last line of a document takes the fence itself, so its white space goes.
        let replaced = hasLineBreak ? NSRange(location: NSMaxRange(line), length: 0) : line
        let marker = nextItemMarker(after: fence, closedOn: line, in: source) ?? ""
        let closed = codeIndentation(of: fence, in: source) + fence.text + newline + marker
        let isLast = NSMaxRange(replaced) == source.length
        return MarkdownBlockEdit(
            replacementRange: replaced,
            replacementString: closed + (marker.isEmpty || isLast ? "" : newline),
            selectedRangeAfterEdit: NSRange(location: replaced.location + closed.utf16.count, length: 0)
        )
    }

    /// The marker for a new list item, if the item that starts with this code has nothing below it.
    /// Return at the end of an item begins the next one, also when the item is code.
    private static func nextItemMarker(
        after fence: MarkdownCodeFence, closedOn line: NSRange, in source: NSString
    ) -> String? {
        let item = source.lineRange(for: NSRange(location: fence.location, length: 0))
        let text = source.substring(with: lineContentRange(in: source, lineRange: item))
        guard fence.endsWithItem,
              let marker = MarkdownBlockMarkerParser.orderedListMarker(in: text)?.nextPrefix
              ?? MarkdownBlockMarkerParser.unorderedListMarker(in: text)?.prefix else { return nil }
        if let below = nextNonBlankLineRange(in: source, startingAt: NSMaxRange(line)),
           !fence.isOutsideItem(below, in: source) { return nil }
        return marker
    }

    private static func inserting(_ text: String, at location: Int) -> MarkdownBlockEdit {
        MarkdownBlockEdit(
            replacementRange: NSRange(location: location, length: 0),
            replacementString: text,
            selectedRangeAfterEdit: NSRange(location: location + text.utf16.count, length: 0)
        )
    }

    private static func nextNonBlankLineRange(in source: NSString, startingAt start: Int) -> NSRange? {
        let text = source.rangeOfCharacter(
            from: CharacterSet.whitespacesAndNewlines.inverted,
            range: NSRange(location: start, length: source.length - start)
        )
        return text.location == NSNotFound
            ? nil
            : source.lineRange(for: NSRange(location: text.location, length: 0))
    }
}

import Foundation
import MarkdownCore

/// Reparents selected list items using the source columns of their neighbors.
/// Keeping the operation on a source item, including its body, makes the
/// Markdown written by a single Tab portable across readers.
enum MarkdownListIndentation {
    private struct Line {
        let range: NSRange
        let content: NSRange
        let indent: (length: Int, column: Int)
        let marker: MarkdownListMarkerGeometry?

        init(in source: NSString, at location: Int) {
            range = source.lineRange(for: NSRange(location: location, length: 0))
            content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: range)
            indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content)
            marker = MarkdownListMarkerGeometry(in: source, line: content)
        }

        var isBlank: Bool { content.length == indent.length }
        var end: Int { NSMaxRange(range) }
    }

    private struct Replacement {
        let range: NSRange
        let text: String

        var delta: Int { text.utf16.count - range.length }
    }

    static func isListItem(in source: NSString, at location: Int) -> Bool {
        Line(in: source, at: location).marker != nil
    }

    static func edit(
        in source: NSString,
        affectedLines: NSRange,
        selection: NSRange,
        direction: MarkdownBlockIndentationDirection
    ) -> MarkdownBlockEdit? {
        var edits: [Replacement] = []
        var cursor = affectedLines.location
        let end = NSMaxRange(affectedLines)

        while cursor < end {
            let first = Line(in: source, at: cursor)
            guard let marker = first.marker else {
                cursor = first.end
                continue
            }
            let target = targetColumn(for: marker, in: source, before: first.range.location, direction: direction)
            let moves = target.map { $0 != marker.indent } ?? false
            var previousDelimiter: unichar?
            repeat {
                let item = Line(in: source, at: cursor)
                guard let itemMarker = item.marker, itemMarker.indent == marker.indent else { break }
                let itemEnd = endOfItem(item, marker: itemMarker, in: source)
                if let target, moves {
                    let startAtOne = direction == .indent && itemMarker.numberRange != nil && previousDelimiter != itemMarker.delimiter
                    appendEdits(for: item, endingAt: itemEnd, marker: itemMarker, target: target,
                                startAtOne: startAtOne, in: source, to: &edits)
                    // A later ordered run following an unordered sibling starts
                    // at one as well, so it can interrupt the previous item's body.
                    previousDelimiter = itemMarker.delimiter
                }
                cursor = itemEnd
            } while cursor < end
        }
        guard let first = edits.first, let last = edits.last else { return nil }
        let range = NSUnionRange(first.range, last.range)
        let replacement = NSMutableString(string: source.substring(with: range))
        for edit in edits.reversed() {
            replacement.replaceCharacters(in: NSRange(location: edit.range.location - range.location, length: edit.range.length), with: edit.text)
        }
        func mapped(_ offset: Int) -> Int {
            var shift = 0
            for edit in edits where edit.range.location <= offset {
                if offset < NSMaxRange(edit.range) {
                    return edit.range.location + shift + min(offset - edit.range.location, edit.text.utf16.count)
                }
                shift += edit.delta
            }
            return offset + shift
        }
        let start = mapped(selection.location)
        let selectionEnd = selection.length == 0 ? start : mapped(NSMaxRange(selection))
        return MarkdownBlockEdit(
            replacementRange: range,
            replacementString: replacement as String,
            selectedRangeAfterEdit: NSRange(location: start, length: selectionEnd - start)
        )
    }

    static func outdentColumn(in source: NSString, lineStart: Int, marker: MarkdownListMarkerGeometry) -> Int {
        let parent = MarkdownListMarkerGeometry.precedingItem(in: source, before: lineStart, atOrAbove: marker.indent - 1)?.marker
        if let parent, marker.indent >= parent.contentColumn {
            return parent.indent
        }
        // Imported documents may contain indented items without a parent.
        // Outdenting them normalizes the source instead of trapping the marker.
        return 0
    }

    private static func targetColumn(
        for marker: MarkdownListMarkerGeometry,
        in source: NSString, before start: Int, direction: MarkdownBlockIndentationDirection
    ) -> Int? {
        switch direction {
        case .indent:
            guard let previous = MarkdownListMarkerGeometry.precedingItem(
                in: source, before: start, atOrAbove: marker.indent
            )?.marker, previous.indent == marker.indent else { return nil }
            return previous.contentColumn
        case .outdent:
            guard marker.indent > 0 else { return nil }
            return outdentColumn(in: source, lineStart: start, marker: marker)
        }
    }

    static func bodyRange(in source: NSString, itemAt location: Int) -> NSRange? {
        let item = Line(in: source, at: location)
        guard let marker = item.marker else { return nil }
        let end = endOfItem(item, marker: marker, in: source)
        return NSRange(location: item.end, length: end - item.end)
    }

    private static func endOfItem(_ item: Line, marker: MarkdownListMarkerGeometry, in source: NSString) -> Int {
        var cursor = item.end
        while cursor < source.length {
            let next = Line(in: source, at: cursor)
            guard next.isBlank || next.indent.column >= marker.contentColumn else { break }
            cursor = next.end
        }
        return cursor
    }

    private static func appendEdits(
        for item: Line, endingAt end: Int, marker: MarkdownListMarkerGeometry,
        target: Int, startAtOne: Bool, in source: NSString, to edits: inout [Replacement]
    ) {
        edits.append(Replacement(range: NSRange(location: item.range.location, length: marker.leadingLength),
                                 text: String(repeating: " ", count: target)))
        var shift = target - marker.indent
        if startAtOne, let digits = marker.numberRange {
            edits.append(Replacement(range: digits, text: "1"))
            shift += 1 - digits.length
        }

        var cursor = item.end
        while cursor < end {
            let line = Line(in: source, at: cursor)
            if !line.isBlank, shift != 0 {
                edits.append(Replacement(range: NSRange(location: cursor, length: line.indent.length),
                                         text: String(repeating: " ", count: max(0, line.indent.column + shift))))
            }
            cursor = line.end
        }
    }
}

import Foundation

extension MarkdownParser {
    func parseBlockquote(line: String, lineRange: NSRange) -> MarkdownBlock? {
        // A blockquote marker indented 4+ columns is an indented code block, not a
        // quote, so cap the recognized indentation at 3 (unlike list markers, which
        // nest at arbitrary depth via the uncapped leadingListIndentLength).
        let indentationLength = line.prefix(3).prefix { $0 == " " }.count
        let markerIndex = line.index(line.startIndex, offsetBy: indentationLength)
        guard markerIndex < line.endIndex, line[markerIndex] == ">" else { return nil }
        let afterMarkerIndex = line.index(after: markerIndex)
        let prefixLength: Int
        if afterMarkerIndex < line.endIndex, isHorizontalWhitespace(line[afterMarkerIndex]) {
            prefixLength = indentationLength + 2
        } else {
            prefixLength = indentationLength + 1
        }
        return prefixedBlock(kind: .quote, prefixLength: prefixLength, lineRange: lineRange)
    }

    func parseListItem(line: String, lineRange: NSRange) -> MarkdownBlock? {
        guard let first = line.first(where: { $0 != " " && $0 != "\t" }),
              first == "-" || first == "*" || first == "+" || ("0"..."9").contains(first) else { return nil }
        let source = line as NSString
        let localRange = NSRange(location: 0, length: source.length)
        guard let marker = MarkdownListMarkerGeometry(in: source, line: localRange) else { return nil }
        let isOrdered = marker.numberRange != nil
        if let task = MarkdownTaskListMarker(in: source, line: localRange, list: marker) {
            return prefixedBlock(
                kind: .taskListItem(isCompleted: task.isCompleted, isOrdered: isOrdered),
                prefixLength: task.contentRange.location,
                lineRange: lineRange
            )
        }
        return prefixedBlock(
            kind: isOrdered ? .orderedListItem : .unorderedListItem,
            prefixLength: marker.prefixRange.length,
            lineRange: lineRange
        )
    }

    private func leadingListIndentLength(in line: String) -> Int {
        var length = 0
        for character in line {
            if character == " " || character == "\t" { length += 1 } else { break }
        }
        return length
    }

    private func prefixedBlock(kind: MarkdownBlock.Kind, prefixLength: Int, lineRange: NSRange) -> MarkdownBlock {
        MarkdownBlock(
            kind: kind,
            sourceRange: lineRange,
            markupRange: NSRange(location: lineRange.location, length: min(prefixLength, lineRange.length)),
            contentRange: NSRange(
                location: lineRange.location + min(prefixLength, lineRange.length),
                length: max(0, lineRange.length - prefixLength)
            )
        )
    }
}

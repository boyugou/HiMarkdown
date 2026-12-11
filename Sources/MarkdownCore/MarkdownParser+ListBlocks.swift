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

    func parseOrderedListItem(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let indentationLength = leadingListIndentLength(in: line)
        let markerStart = line.index(line.startIndex, offsetBy: indentationLength)
        let markerLine = line[markerStart...]
        // CommonMark: one to nine ASCII digits; anything longer is plain text.
        let digits = markerLine.prefix { ("0"..."9").contains($0) }
        guard !digits.isEmpty, digits.count <= MarkdownListMarkerGeometry.maximumOrderedDigits else { return nil }
        let separatorIndex = line.index(markerStart, offsetBy: digits.count)
        guard separatorIndex < line.endIndex,
              line[separatorIndex] == "." || line[separatorIndex] == ")" else { return nil }
        let spaceIndex = line.index(after: separatorIndex)
        let prefixLength: Int
        if spaceIndex == line.endIndex {
            prefixLength = indentationLength + digits.count + 1
        } else {
            guard isHorizontalWhitespace(line[spaceIndex]) else { return nil }
            prefixLength = indentationLength + digits.count + 2
        }
        return prefixedBlock(kind: .orderedListItem, prefixLength: prefixLength, lineRange: lineRange)
    }

    func parseUnorderedListItem(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let indentationLength = leadingListIndentLength(in: line)
        let markerIndex = line.index(line.startIndex, offsetBy: indentationLength)
        guard markerIndex < line.endIndex,
              line[markerIndex] == "-" || line[markerIndex] == "*" || line[markerIndex] == "+" else { return nil }
        let spaceIndex = line.index(after: markerIndex)
        let prefixLength: Int
        if spaceIndex == line.endIndex {
            prefixLength = indentationLength + 1
        } else {
            guard isHorizontalWhitespace(line[spaceIndex]) else { return nil }
            prefixLength = indentationLength + 2
        }
        return prefixedBlock(kind: .unorderedListItem, prefixLength: prefixLength, lineRange: lineRange)
    }

    func parseTaskListItem(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let indentationLength = leadingListIndentLength(in: line)
        guard line.count >= indentationLength + 5 else { return nil }
        let bulletIndex = line.index(line.startIndex, offsetBy: indentationLength)
        guard isTaskListBullet(line[bulletIndex]) else { return nil }
        let separatorIndex = line.index(after: bulletIndex)
        guard separatorIndex < line.endIndex,
              isHorizontalWhitespace(line[separatorIndex]) else { return nil }
        let checkboxStart = line.index(after: separatorIndex)
        guard line.distance(from: checkboxStart, to: line.endIndex) >= 3 else { return nil }
        let checkboxEnd = line.index(checkboxStart, offsetBy: 2)
        guard line[checkboxStart] == "[", line[checkboxEnd] == "]" else { return nil }
        let stateIndex = line.index(after: checkboxStart)
        let isCompleted: Bool
        switch line[stateIndex] {
        case " ": isCompleted = false
        case "x", "X": isCompleted = true
        default: return nil
        }
        let trailingSeparatorIndex = line.index(after: checkboxEnd)
        let prefixLength: Int
        if trailingSeparatorIndex == line.endIndex {
            prefixLength = indentationLength + 5
        } else {
            guard isHorizontalWhitespace(line[trailingSeparatorIndex]) else { return nil }
            prefixLength = indentationLength + 6
        }
        return prefixedBlock(kind: .taskListItem(isCompleted: isCompleted), prefixLength: prefixLength, lineRange: lineRange)
    }

    private func leadingListIndentLength(in line: String) -> Int {
        var length = 0
        for character in line {
            if character == " " || character == "\t" { length += 1 } else { break }
        }
        return length
    }

    private func isTaskListBullet(_ character: Character?) -> Bool {
        character == "-" || character == "+" || character == "*"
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

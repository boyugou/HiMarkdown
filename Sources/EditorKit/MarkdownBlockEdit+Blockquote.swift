import Foundation

public extension MarkdownBlockEditor {
    /// Wraps the selected lines in a quote, whatever they are, or removes one level when all of
    /// them are quoted.
    static func blockquoteEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else { return nil }
        var lines = affectedLineRange(in: source, selectedRange: selectedRange)
        var selected: [MarkdownStyledLine] = []
        var next: MarkdownStyledLine? = MarkdownStyledLine(in: source, at: lines.location)
        while let line = next, selected.isEmpty || line.range.location < NSMaxRange(lines) {
            selected.append(line)
            // A heading takes its underline along.
            if let underline = line.underline(in: source) { lines = NSUnionRange(lines, underline.range) }
            next = line.next(in: source)
        }
        let isEmptyLine = selected.count == 1 && selected[0].isBlank && selected[0].quoteDepth == 0
        if isEmptyLine, let start = blankLineMarkerEdit("> ", in: source, selection: selectedRange) { return start }

        func prefixLength(_ line: MarkdownStyledLine) -> Int? {
            MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: source.substring(with: line.range))
        }
        let isBare = { (line: MarkdownStyledLine) in line.isBlank && line.quoteDepth == 0 }
        let removes = selected.allSatisfy { isBare($0) || prefixLength($0) != nil }
        var edits: [MarkdownBlockEdit.SourceReplacement] = []
        if removes, let first = selected.first, first.quoteDepth == 1, !first.isBlank, first.heading == nil,
           let above = first.previous(in: source), above.quoteDepth > 0, !above.isBlank {
            // Without a blank line, the text would still be a part of the quote above.
            let newline = inferredNewline(in: source, lineRange: above.range, insertionLocation: lines.location)
            edits.append(.init(range: NSRange(location: lines.location, length: 0), text: newline))
        }
        for line in selected where !isBare(line) {
            let length = prefixLength(line)
            if removes, let length {
                edits.append(.init(range: NSRange(location: line.range.location, length: length), text: ""))
            } else if length == nil {
                edits.append(.init(range: NSRange(location: line.range.location, length: 0), text: "> "))
            }
        }
        if !removes, let last = selected.last, !isBare(last), let next, next.isPlainText, next.quoteDepth == 0 {
            edits.append(.init(
                range: NSRange(location: next.range.location, length: 0), text: next.separator(from: last, in: source)
            ))
        }
        return wholeLineEdit(edits, lines: lines, in: source, selection: selectedRange)
    }
}

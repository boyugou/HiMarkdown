import Foundation

extension MarkdownParser {
    /// Settles the kind of a line that depends on the lines above it. `parseBlock` sees a line
    /// alone, so it cannot know that indented text goes on with a paragraph or belongs to a list
    /// item. Returns the fence when the line opens fenced code.
    func settleLine(
        at index: Int, in lines: inout [MarkdownBlock], source: NSString, context: inout MarkdownLineContext
    ) -> MarkdownCodeFence? {
        let line = lines[index]
        let range = line.sourceRange
        let first = source.character(at: range.location)
        let indent = first == 0x20 || first == 0x09
            ? MarkdownListMarkerGeometry.leadingIndent(in: source, line: range)
            : (length: 0, column: 0)
        let itemColumn = context.enterLine(atColumn: indent.column, in: source)
        let isBeyondItem = indent.column - itemColumn > MarkdownCodeFence.maximumIndent
        let followedCode = context.followsIndentedCode
        context.followsIndentedCode = false

        switch line.kind {
        case .fencedCodeDelimiter:
            return MarkdownCodeFence(
                in: source, at: range.location + indent.length, end: NSMaxRange(range),
                column: indent.column, itemColumn: itemColumn, endsWithItem: false
            )

        case .indentedCodeBlock where itemColumn > 0 && !isBeyondItem:
            // The item takes up the indentation. The line is what its text alone would be.
            if let fence = MarkdownCodeFence(
                in: source, at: range.location + indent.length, end: NSMaxRange(range),
                column: indent.column, itemColumn: itemColumn, endsWithItem: true
            ) {
                lines[index] = fencedCodeDelimiter(range, infoStart: fence.location + fence.count)
                return fence
            }
            if context.followsText || isParagraph(source.substring(with: range).drop { $0 == " " || $0 == "\t" }) {
                lines[index] = .paragraph(range)
            }

        case .indentedCodeBlock:
            if context.followsText {
                // Indented code cannot interrupt a paragraph.
                lines[index] = .paragraph(range)
            } else {
                context.followsIndentedCode = true
                if itemColumn > 0 { lines[index] = indentedCode(range, from: itemColumn, in: source) }
            }

        case .unorderedListItem, .orderedListItem, .taskListItem:
            if isBeyondItem, followedCode {
                context.followsIndentedCode = true
                lines[index] = indentedCode(range, from: itemColumn, in: source)
                return nil
            }
            context.openItem(range)
            guard line.beginsWithFenceMarker(in: source),
                  let marker = MarkdownListMarkerGeometry(in: source, line: range) else { return nil }
            return MarkdownCodeFence(behind: marker, in: source, line: range)

        case .referenceDefinition where context.followsText && !isTableRow(above: index, in: lines, source: source):
            // A definition cannot interrupt a paragraph. A table does not take it in either.
            lines[index] = .paragraph(range)

        default:
            break
        }
        return nil
    }

    /// Whether `[label]:` stands alone on the line.
    private func isDefinitionLabel(_ line: String) -> Bool {
        referenceLabel(in: line).map { label in
            line.utf16.dropFirst(label.end).allSatisfy { $0 == 0x20 || $0 == 0x09 }
        } ?? false
    }

    private func isParagraph(_ text: Substring) -> Bool {
        parseBlock(line: String(text), lineRange: NSRange(location: 0, length: text.utf16.count)).kind == .paragraph
    }

    /// Code that starts four columns to the right of `column`.
    private func indentedCode(_ line: NSRange, from column: Int, in source: NSString) -> MarkdownBlock {
        let markup = MarkdownListMarkerGeometry.leadingLength(in: source, line: line, column: column + 4)
        return MarkdownBlock(
            kind: .indentedCodeBlock,
            sourceRange: line,
            markupRange: NSRange(location: line.location, length: markup),
            contentRange: NSRange(location: line.location + markup, length: line.length - markup)
        )
    }

    private func isTableRow(above index: Int, in lines: [MarkdownBlock], source: NSString) -> Bool {
        index > 0 && lines[index - 1].kind == .paragraph
            && source.range(of: "|", options: .literal, range: lines[index - 1].sourceRange).location != NSNotFound
    }

    /// A link reference definition whose address or title is on a line below its label. The title
    /// can also be on a line below an address that follows the label directly.
    func definitionOverSeveralLines(
        at index: Int, in lines: [MarkdownBlock], source: NSString
    ) -> (block: MarkdownBlock, nextIndex: Int)? {
        let first = lines[index]
        guard first.kind == .referenceDefinition || first.kind == .paragraph else { return nil }
        let start = first.sourceRange.location
        guard source.character(at: MarkdownParser.trimmingBlanks(first.sourceRange, in: source).location) == 0x5B
        else { return nil }
        func definition(through last: Int) -> (block: MarkdownBlock, hasTitle: Bool)? {
            let range = NSRange(location: start, length: NSMaxRange(lines[last].sourceRange) - start)
            guard let parsed = referenceDefinition(from: source.substring(with: range)) else { return nil }
            return (
                MarkdownBlock(
                    kind: .referenceDefinition, sourceRange: range, markupRange: range, contentRange: range
                ),
                parsed.title != nil
            )
        }
        func continues(_ line: Int) -> Bool {
            line < lines.count && (lines[line].kind == .paragraph || lines[line].kind == .indentedCodeBlock)
        }

        var last = index
        if first.kind == .paragraph {
            guard isDefinitionLabel(source.substring(with: first.sourceRange)), continues(index + 1) else { return nil }
            last = index + 1
        }
        guard let shorter = definition(through: last) else { return nil }
        if !shorter.hasTitle, continues(last + 1), let longer = definition(through: last + 1), longer.hasTitle {
            return (longer.block, last + 2)
        }
        return last > index ? (shorter.block, last + 1) : nil
    }

    /// `range` without the spaces and tabs at its two ends.
    static func trimmingBlanks(_ range: NSRange, in source: NSString) -> NSRange {
        func isBlank(_ location: Int) -> Bool {
            let unit = source.character(at: location)
            return unit == 0x20 || unit == 0x09
        }
        var start = range.location
        var end = NSMaxRange(range)
        while end > start, isBlank(end - 1) { end -= 1 }
        while start < end, isBlank(start) { start += 1 }
        return NSRange(location: start, length: end - start)
    }
}

extension MarkdownBlock {
    static func paragraph(_ line: NSRange) -> MarkdownBlock {
        MarkdownBlock(kind: .paragraph, sourceRange: line, markupRange: nil, contentRange: line)
    }

    /// Whether the line holds text that the next line can go on with.
    func holdsText(in source: NSString) -> Bool {
        switch kind {
        case .paragraph: true
        case .unorderedListItem, .orderedListItem, .taskListItem:
            MarkdownParser.trimmingBlanks(contentRange, in: source).length > 0
        default: false
        }
    }

    /// A cheap test before the columns of a list item are measured.
    fileprivate func beginsWithFenceMarker(in source: NSString) -> Bool {
        var location = contentRange.location
        while location < NSMaxRange(contentRange) {
            switch source.character(at: location) {
            case 0x20, 0x09: location += 1
            case 0x60, 0x7E: return true
            default: return false
            }
        }
        return false
    }
}

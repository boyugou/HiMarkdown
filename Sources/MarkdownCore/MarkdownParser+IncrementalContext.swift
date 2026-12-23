import Foundation

/// The kind of an indented line depends on the list item and the code above it, however many blank
/// lines are between them (`MarkdownLineContext`). A slice of the document is therefore parsed in
/// the context that the text above it hands down, and it can only be spliced in when it hands on
/// what it handed on before the edit.
extension MarkdownParser {
    /// The context at a slice that starts at `location`. `blocks` are those of `source` up to there.
    func context(
        ofSlice slice: NSRange, in source: NSString, blocks: [MarkdownBlock]
    ) -> MarkdownLineContext {
        if let first = firstLine(from: slice.location, to: NSMaxRange(slice), in: source), !first.isIndented {
            return MarkdownLineContext()
        }

        // Nothing reaches below a line without indentation, so the search ends at the last one.
        var start = 0
        for block in blocks.reversed() {
            let location = block.sourceRange.location
            guard location > start, location < slice.location, block.sourceRange.length > 0,
                  block.kind != .fencedCodeDelimiter, !Self.isBlank(at: location, in: source),
                  source.character(at: location) != 0x5B,
                  Self.isNewline(at: location - 1, in: source) else { continue }
            start = location
        }
        var holdsList = false
        var last: MarkdownBlock?
        for block in blocks {
            let range = block.sourceRange
            guard range.location >= start, range.location < slice.location, block.kind != .blank else { continue }
            switch block.kind {
            case .unorderedListItem, .orderedListItem, .taskListItem: holdsList = true
            default: break
            }
            if last.map({ $0.sourceRange.location < range.location }) ?? true { last = block }
        }
        guard holdsList else {
            var context = MarkdownLineContext()
            context.followsIndentedCode = last?.kind == .indentedCodeBlock
            return context
        }
        var context = MarkdownLineContext()
        advance(&context, over: NSRange(location: start, length: slice.location - start), in: source)
        return context
    }

    /// Code in a list item can end without a closing fence, at the first line outside of the item.
    /// Whether the code above the slice still ends at the same line.
    func codeAboveStillEnds(before slice: NSRange, in source: NSString, prior: ParsedMarkdown) -> Bool {
        guard codeOfAnItemMayEnd(above: slice.location, in: source) else { return true }
        guard let code = prior.blocks.last(where: { block in
            guard case .fencedCodeBlock = block.kind, block.trailingMarkupRange == nil else { return false }
            return NSMaxRange(block.sourceRange) <= slice.location
        }) else { return true }
        let end = NSMaxRange(code.sourceRange)
        let priorSource = prior.source as NSString
        guard let before = firstLine(from: end, to: priorSource.length, in: priorSource),
              before.textLocation >= slice.location else { return true }
        guard let after = firstLine(from: end, to: source.length, in: source) else { return false }
        return before.textLocation == after.textLocation && !before.isIndented && !after.isIndented
    }

    /// Such code ends with an indented line or with its fence. The last line of text above shows
    /// that without a search through all blocks.
    private func codeOfAnItemMayEnd(above location: Int, in source: NSString) -> Bool {
        var end = location
        while end > 0, Self.isBlank(at: end - 1, in: source) || Self.isNewline(at: end - 1, in: source) { end -= 1 }
        guard end > 0 else { return false }
        let line = source.lineRange(for: NSRange(location: end - 1, length: 0))
        return Self.isBlank(at: line.location, in: source) || ["```", "~~~"].contains {
            source.range(of: $0, options: .literal, range: line).location != NSNotFound
        }
    }

    /// Whether the lines below the slice find the context that they had before the edit.
    /// `leaving` is what the slice hands on now.
    func handsOnTheSame(
        _ leaving: MarkdownLineContext, below end: Int, in source: NSString,
        oldSlice: NSRange, prior: ParsedMarkdown
    ) -> Bool {
        guard let next = firstLine(from: end, to: source.length, in: source) else { return true }
        let isDefinitionLike = next.isAdjacent && source.character(at: next.textLocation) == 0x5B
        guard next.isIndented || isDefinitionLike else { return true }
        let oldSource = prior.source as NSString
        // A definition below a line with a pipe can be a definition below a table.
        func endsWithPipe(_ text: NSString, _ end: Int) -> Bool {
            let line = text.lineRange(for: NSRange(location: max(0, end - 1), length: 0))
            return text.range(of: "|", options: .literal, range: line).location != NSNotFound
        }
        if isDefinitionLike, endsWithPipe(source, end) != endsWithPipe(oldSource, NSMaxRange(oldSlice)) {
            return false
        }

        var before = context(ofSlice: oldSlice, in: oldSource, blocks: prior.blocks)
        advance(&before, over: oldSlice, in: oldSource)
        return next.isIndented ? leaving == before : leaving.followsText == before.followsText
    }

    /// Takes the context over some whole lines.
    private func advance(_ context: inout MarkdownLineContext, over range: NSRange, in source: NSString) {
        let text = source.substring(with: range)
        var lines = lineBlocks(of: text)
        _ = parseAbsorbingBlocks(
            from: &lines, source: text, startsDocument: range.location == 0, context: &context
        )
    }

    /// The first line that is not blank.
    private func firstLine(
        from start: Int, to end: Int, in source: NSString
    ) -> (textLocation: Int, isIndented: Bool, isAdjacent: Bool)? {
        var location = start
        var isIndented = false
        var isAdjacent = true
        while location < end {
            if Self.isNewline(at: location, in: source) {
                isIndented = false
                isAdjacent = false
            } else if Self.isBlank(at: location, in: source) {
                isIndented = true
            } else {
                return (location, isIndented, isAdjacent)
            }
            location += 1
        }
        return nil
    }

    private static func isBlank(at location: Int, in source: NSString) -> Bool {
        source.character(at: location) == 0x20 || source.character(at: location) == 0x09
    }

    private static func isNewline(at location: Int, in source: NSString) -> Bool {
        source.character(at: location) == 0x0A || source.character(at: location) == 0x0D
    }
}

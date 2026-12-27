import Foundation

/// Lines around an edit that parse the same alone as inside the document.
///
/// A blank line ends every block except the ones that run to a closer of their own (fenced code,
/// display math, HTML comments), and inline text pairs only inside one block or one run of paragraph
/// or quote lines. Lines with an unchanged blank line, or an end of the document, on both sides
/// therefore depend on nothing else, whatever the edit formed or took apart between them. That
/// holds for all of those constructs at once, so it needs no rule for each kind of block.
extension MarkdownReparseWindowPlanner {
    /// A window of this length is parsed and styled about as fast as a single line, so the exact
    /// window is preferred to the narrower one that the rules for each kind of block allow.
    static let promptWindowLength = 4096

    /// The smallest self-contained window that covers the edit, or nil when the edit may reach the
    /// rest of the document. `sortedBlocks` and `editRange` are in the coordinates of the last
    /// parse, and `editDelta` is the change in length since. The window can hold an opener without
    /// its closer; the parse of the window finds that and gives way to a parse of the whole text.
    func selfContainedWindow(
        source: NSString,
        sortedBlocks: [MarkdownBlock],
        editRange: NSRange,
        editDelta: Int,
        blockIndex: MarkdownSourceRangeIndex? = nil
    ) -> NSRange? {
        let changedEnd = NSMaxRange(editRange) + editDelta
        guard editRange.location >= 0, changedEnd >= editRange.location, changedEnd <= source.length else { return nil }
        let changed = NSRange(location: editRange.location, length: changedEnd - editRange.location)
        let lines = SourceLines(source)
        if let block = closedBlockWindow(
            changed: changed, lines: lines, sortedBlocks: sortedBlocks,
            editRange: editRange, editDelta: editDelta, blockIndex: blockIndex
        ) {
            return block
        }

        var start = lines.start(ofLineAt: changed.location)
        while start > 0 {
            let line = NSRange(
                location: lines.start(ofLineAt: start - 1),
                length: start - lines.start(ofLineAt: start - 1)
            )
            start = line.location
            if lines.isBlank(line) { break }
        }
        var end = lines.end(ofLineAt: changedEnd)
        while end < source.length {
            let line = NSRange(location: end, length: lines.end(ofLineAt: end) - end)
            end = NSMaxRange(line)
            if lines.isBlank(line) { break }
        }
        let window = NSRange(location: start, length: end - start)
        let priorEnd = end - editDelta
        guard priorEnd >= start, MarkdownParser.isWorthSplicing(window, newLength: source.length) else { return nil }

        // A blank line inside one of these blocks ends nothing, and an open one takes in all that follows.
        let touching = blockIndex?.candidateIndices(touching: NSRange(location: start, length: priorEnd - start))
            ?? sortedBlocks.indices
        for index in touching {
            let block = sortedBlocks[index]
            guard block.kind.runsToItsCloser else { continue }
            let isOpen = block.isOpen(atEndOf: source.length - editDelta)
            let reaches = block.sourceRange.location < priorEnd
                && (NSMaxRange(block.sourceRange) > start || isOpen)
            guard reaches else { continue }
            if isOpen || block.sourceRange.location < start || NSMaxRange(block.sourceRange) > priorEnd { return nil }
        }
        return commentCrosses(edgeOf: window, in: source) ? nil : window
    }

    /// Whether an HTML comment can run from above the window into it, or from it to the text below.
    /// `<!--` is text until a `-->` follows it anywhere, so the prior blocks do not show this.
    private func commentCrosses(edgeOf window: NSRange, in source: NSString) -> Bool {
        func last(_ marker: String, in range: NSRange) -> Int? {
            let found = source.range(of: marker, options: [.literal, .backwards], range: range)
            return found.location == NSNotFound ? nil : found.location
        }
        // The last opener that no `-->` in the same range closes. The dashes of `<!-->` close nothing.
        func isOpen(in range: NSRange) -> Bool {
            guard let opener = last("<!--", in: range) else { return false }
            return (last("-->", in: range) ?? -1) < opener + 4
        }
        if last("-->", in: window) != nil, isOpen(in: NSRange(location: 0, length: window.location)) { return true }
        guard isOpen(in: window) else { return false }
        let below = NSRange(location: NSMaxRange(window), length: source.length - NSMaxRange(window))
        return source.range(of: "-->", options: .literal, range: below).location != NSNotFound
    }

    /// The whole of a closed code or math block when the edit stays between its two delimiter lines
    /// and writes no line that could close it.
    private func closedBlockWindow(
        changed: NSRange,
        lines: SourceLines,
        sortedBlocks: [MarkdownBlock],
        editRange: NSRange,
        editDelta: Int,
        blockIndex: MarkdownSourceRangeIndex?
    ) -> NSRange? {
        let candidates = blockIndex?.candidateIndices(touching: editRange) ?? sortedBlocks.indices
        for index in candidates {
            let block = sortedBlocks[index]
            let closers: [String]
            switch block.kind {
            case .fencedCodeBlock: closers = ["```", "~~~"]
            case .mathBlock: closers = ["$$"]
            default: continue
            }
            guard let opener = block.markupRange, let closer = block.trailingMarkupRange,
                  NSMaxRange(opener) < editRange.location, NSMaxRange(editRange) < closer.location else { continue }
            let closerStart = closer.location + editDelta
            let openerEnd = lines.end(ofLineAt: opener.location)
            // Both delimiters still have their lines to themselves.
            guard openerEnd <= changed.location, openerEnd > NSMaxRange(opener),
                  lines.start(ofLineAt: closerStart) == closerStart else { return nil }
            var line = lines.start(ofLineAt: changed.location)
            while line <= NSMaxRange(changed), line < closerStart {
                let end = lines.end(ofLineAt: line)
                let text = lines.text(NSRange(location: line, length: end - line))
                    .drop { $0 == " " || $0 == "\t" || $0 == "\u{FEFF}" }
                // `-->` can also close a comment that opened above the block.
                if closers.contains(where: { text.hasPrefix($0) }) || text.contains("-->") { return nil }
                // And `---` can close front matter that a line at the start of the document opens.
                if ["---", "+++", "..."].contains(where: { text.hasPrefix($0) }), lines.source.length > 3,
                   ["---", "+++"].contains(lines.source.substring(to: 3)) { return nil }
                line = end
            }
            let start = lines.start(ofLineAt: opener.location)
            let window = NSRange(location: start, length: lines.end(ofLineAt: closerStart) - start)
            return MarkdownParser.isWorthSplicing(window, newLength: lines.source.length) ? window : nil
        }
        return nil
    }
}

private extension MarkdownBlock.Kind {
    /// Whether the block goes on through blank lines until its closer.
    var runsToItsCloser: Bool {
        switch self {
        case .fencedCodeBlock, .mathBlock, .htmlComment, .frontMatter: true
        default: false
        }
    }
}

extension MarkdownBlock {
    /// Whether no closing fence ends this code or math block before the end of the text, so that
    /// more text would be part of it. Code in a list item can also end with the item.
    func isOpen(atEndOf length: Int) -> Bool {
        switch kind {
        case .fencedCodeBlock, .mathBlock:
            // A line break at the end of the text is not part of the block.
            trailingMarkupRange == nil && NSMaxRange(sourceRange) + 2 >= length
        default:
            false
        }
    }
}

/// Lines as the parser splits them. `NSString.lineRange(for:)` also ends a line at a line separator
/// (U+2028), which the parser reads as text.
private struct SourceLines {
    let source: NSString

    init(_ source: NSString) { self.source = source }

    func start(ofLineAt location: Int) -> Int {
        var start = location
        while start > 0 {
            let previous = source.character(at: start - 1)
            if previous == 0x0A { break }
            // Between the two halves of a CRLF is still the line that they end.
            if previous == 0x0D, !(start < source.length && source.character(at: start) == 0x0A) { break }
            start -= 1
        }
        return start
    }

    /// Past the line's terminator.
    func end(ofLineAt location: Int) -> Int {
        var end = location
        while end < source.length {
            let unit = source.character(at: end)
            end += 1
            if unit == 0x0A { break }
            if unit == 0x0D {
                if end < source.length, source.character(at: end) == 0x0A { end += 1 }
                break
            }
        }
        return end
    }

    func text(_ line: NSRange) -> Substring {
        let text = source.substring(with: line)
        return text.prefix { !["\n", "\r", "\r\n"].contains($0) }
    }

    func isBlank(_ line: NSRange) -> Bool {
        for location in line.location..<NSMaxRange(line) {
            switch source.character(at: location) {
            case 0x20, 0x09, 0x0A, 0x0D: continue
            default: return false
            }
        }
        return true
    }
}

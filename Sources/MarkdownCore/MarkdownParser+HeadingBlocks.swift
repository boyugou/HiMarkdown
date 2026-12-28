import Foundation

extension MarkdownParser {
    func parseSetextHeadings(
        from blocks: [MarkdownBlock],
        source: String,
        excluding excludedIndex: MarkdownRangeOverlapIndex
    ) -> [MarkdownBlock] {
        var parsedBlocks: [MarkdownBlock] = []
        var index = 0

        while index < blocks.count {
            let block = blocks[index]

            if block.kind == .paragraph, !excludedIndex.intersects(block.sourceRange) {
                // Scan forward over consecutive paragraph lines for a setext
                // underline. The underline ends the heading; all paragraph
                // lines before it form the (multi-line) heading content. The
                // underline may be classified as a paragraph (`===`/`---` lines
                // get the default paragraph kind) or as a thematic break
                // (`---`), so check both before continuing the run.
                var scan = index + 1
                var underlineIndex = -1
                while scan < blocks.count, !excludedIndex.intersects(blocks[scan].sourceRange) {
                    if (blocks[scan].kind == .paragraph || blocks[scan].kind == .thematicBreak),
                       setextHeadingLevel(for: blocks[scan], source: source) != nil {
                        underlineIndex = scan
                        break
                    }
                    if blocks[scan].kind == .paragraph {
                        scan += 1
                    } else {
                        break
                    }
                }
                if underlineIndex > index,
                   let heading = makeSetextHeading(
                       firstContentBlock: blocks[index],
                       lastContentBlock: blocks[underlineIndex - 1],
                       underlineBlock: blocks[underlineIndex],
                       source: source
                   ) {
                    parsedBlocks.append(heading)
                    index = underlineIndex + 1
                    continue
                }
                // No setext underline in the contiguous paragraph run
                // `[index, scan)`, so none of those lines can begin a setext
                // heading: emit them all and skip past the run. Advancing by one
                // and re-scanning the same run from each line made a long run of
                // consecutive non-blank lines (a big list/table/unwrapped prose)
                // O(n²).
                if scan > index {
                    parsedBlocks.append(contentsOf: blocks[index..<scan])
                    index = scan
                    continue
                }
            }
            parsedBlocks.append(block)
            index += 1
        }

        return parsedBlocks
    }

    /// Parses one ATX heading line, in line-relative UTF-16 coordinates.
    /// Callers supply a content line without its terminator or enclosing markup.
    public func parseATXHeadingLine(_ line: String) -> MarkdownBlock? {
        parseHeading(line: line, lineRange: NSRange(location: 0, length: line.utf16.count))
    }

    func parseHeading(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let indentationLength = leadingMarkdownIndentLength(in: line)
        guard indentationLength <= 3 else { return nil }
        let markerStart = line.index(line.startIndex, offsetBy: indentationLength)
        var level = 0
        for character in line[markerStart...] {
            if character == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let afterMarkerIndex = line.index(markerStart, offsetBy: level)
        if afterMarkerIndex == line.endIndex {
            return MarkdownBlock(
                kind: .heading(level: level),
                sourceRange: lineRange,
                markupRange: NSRange(location: lineRange.location, length: indentationLength + level),
                contentRange: NSRange(location: lineRange.location + indentationLength + level, length: 0)
            )
        }
        guard isHorizontalWhitespace(line[afterMarkerIndex]) else { return nil }
        let markupLength = indentationLength + level + 1
        let closingMarkerRange = headingClosingMarkerRange(
            line: line,
            lineRange: lineRange,
            contentStartOffset: markupLength
        )
        var contentEnd = closingMarkerRange?.location ?? (lineRange.location + lineRange.length)
        // Trailing space/tab on the line are not part of heading content per
        // CommonMark; trim them so the content range doesn't render trailing
        // whitespace or pull a hard-break span into the heading.
        let lineStart = lineRange.location
        let contentStart = lineStart + markupLength
        let nsLine = line as NSString
        while contentEnd > contentStart {
            let c = nsLine.character(at: contentEnd - 1 - lineStart)
            if c == 0x20 || c == 0x09 { contentEnd -= 1 } else { break }
        }
        return MarkdownBlock(
            kind: .heading(level: level),
            sourceRange: lineRange,
            markupRange: NSRange(location: lineRange.location, length: markupLength),
            trailingMarkupRange: closingMarkerRange,
            contentRange: NSRange(
                location: contentStart,
                length: max(0, contentEnd - contentStart)
            )
        )
    }

    private func makeSetextHeading(
        firstContentBlock: MarkdownBlock,
        lastContentBlock: MarkdownBlock,
        underlineBlock: MarkdownBlock,
        source: String
    ) -> MarkdownBlock? {
        guard let level = setextHeadingLevel(for: underlineBlock, source: source) else { return nil }
        let sourceEnd = underlineBlock.sourceRange.location + underlineBlock.sourceRange.length
        // Content spans from the first paragraph line to the last (the lines
        // between are also content), trailing whitespace trimmed off the end.
        let contentStart = firstContentBlock.contentRange.location
        let contentEnd = NSMaxRange(lastContentBlock.contentRange)
        let fullContent = NSRange(location: contentStart, length: max(0, contentEnd - contentStart))
        return MarkdownBlock(
            kind: .heading(level: level),
            sourceRange: NSRange(
                location: firstContentBlock.sourceRange.location,
                length: sourceEnd - firstContentBlock.sourceRange.location
            ),
            markupRange: underlineBlock.sourceRange,
            contentRange: trailingWhitespaceTrimmedRange(fullContent, in: source)
        )
    }

    /// Returns `range` with trailing space/tab characters removed.
    private func trailingWhitespaceTrimmedRange(_ range: NSRange, in source: String) -> NSRange {
        let nsSource = source as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= nsSource.length else { return range }
        var end = NSMaxRange(range)
        while end > range.location {
            let c = nsSource.character(at: end - 1)
            if c == 0x20 || c == 0x09 { end -= 1 } else { break }
        }
        return NSRange(location: range.location, length: end - range.location)
    }

    private func setextHeadingLevel(for block: MarkdownBlock, source: String) -> Int? {
        guard block.kind == .paragraph || block.kind == .thematicBreak else { return nil }
        return setextUnderlineLevel(in: (source as NSString).substring(with: block.sourceRange))
    }

    /// Checks the underline line's shape. Document parsing determines whether
    /// the line actually belongs to a heading or is literal source.
    public func setextUnderlineLevel(in line: String) -> Int? {
        let indentationLength = leadingMarkdownIndentLength(in: line)
        guard indentationLength <= 3 else { return nil }
        let contentStart = line.index(line.startIndex, offsetBy: indentationLength)
        let trimmed = line[contentStart...].trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.allSatisfy({ $0 == "=" }) { return 1 }
        if trimmed.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    private func headingClosingMarkerRange(line: String, lineRange: NSRange, contentStartOffset: Int) -> NSRange? {
        let nsLine = line as NSString
        var hashEnd = nsLine.length
        while hashEnd > contentStartOffset, isHorizontalWhitespace(nsLine.character(at: hashEnd - 1)) {
            hashEnd -= 1
        }
        var hashStart = hashEnd
        while hashStart > contentStartOffset,
              nsLine.substring(with: NSRange(location: hashStart - 1, length: 1)) == "#" {
            hashStart -= 1
        }
        guard hashStart < hashEnd else { return nil }
        let closingStart: Int
        if hashStart == contentStartOffset {
            // Empty content (`## ##` or `## #`): the opening markup's trailing
            // space already serves as the separator, so the closing hashes are
            // valid even though no whitespace sits between them and the content.
            closingStart = hashStart
        } else {
            // Non-empty content: the closing hashes must be preceded by
            // whitespace (otherwise the `#`s are part of the content).
            let preceding = hashStart - 1
            guard preceding >= contentStartOffset,
                  isHorizontalWhitespace(nsLine.character(at: preceding)) else {
                return nil
            }
            var walk = preceding
            while walk > contentStartOffset,
                  isHorizontalWhitespace(nsLine.character(at: walk - 1)) {
                walk -= 1
            }
            closingStart = walk
        }
        return NSRange(location: lineRange.location + closingStart, length: nsLine.length - closingStart)
    }
}

public extension MarkdownBlock {
    /// The heading that starts on the line of this list item, as in `- ## Title`, in the
    /// coordinates of the document. The line stays a line of the list. A task has no heading,
    /// because its text starts with the checkbox.
    func headingOfListItem(in source: NSString) -> MarkdownBlock? {
        guard kind == .unorderedListItem || kind == .orderedListItem,
              NSMaxRange(contentRange) <= source.length else { return nil }
        // Most items have none, so do not copy their text.
        var start = contentRange.location
        while start < NSMaxRange(contentRange), source.character(at: start) == 0x20 { start += 1 }
        guard start < NSMaxRange(contentRange), source.character(at: start) == 0x23 else { return nil }
        let parser = MarkdownParser()
        guard let heading = parser.parseATXHeadingLine(source.substring(with: contentRange)),
              !heading.isEmptyHeading else { return nil }
        return parser.shift(heading, by: contentRange.location)
    }
}

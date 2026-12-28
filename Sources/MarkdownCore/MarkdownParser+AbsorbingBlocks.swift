import Foundation

extension MarkdownParser {
    /// The blocks that absorb every line between an opener and a closer.
    struct AbsorbingBlocks {
        var frontMatter: [MarkdownBlock] = []
        var htmlComments: [MarkdownBlock] = []
        var htmlBlocks: [MarkdownBlock] = []
        var fencedCode: [MarkdownBlock] = []
        /// The opening fences that stand behind a list marker. The other fences are lines of their own.
        var itemFences: [MarkdownBlock] = []
        var math: [MarkdownBlock] = []
        /// Link reference definitions that take more than one line.
        var definitions: [MarkdownBlock] = []
        /// Where the text behind a comment starts, on the comment's last line.
        var textBehindComments: Set<Int> = []

        var all: [MarkdownBlock] {
            frontMatter + htmlComments + htmlBlocks + fencedCode + itemFences + math + definitions
        }
    }

    /// Settles the kinds of the lines that depend on the lines above them, and assembles the front
    /// matter, fenced code, display math, HTML comment, raw HTML and definition blocks that take in
    /// several lines, in one left-to-right pass. The first opener wins: a line that would open
    /// another kind inside an open block is content of that block, so these blocks never overlap
    /// and none is cut short by another. Resolving them one kind at a time, each excluding the
    /// kinds found before it, let a later kind's opener sit inside an earlier kind's span, or
    /// pair with a closer that belongs to somewhere else.
    ///
    /// `context` is what the text above the first line hands down, and afterwards what the last
    /// line hands on.
    func parseAbsorbingBlocks(
        from lineBlocks: inout [MarkdownBlock], source: String, startsDocument: Bool,
        context: inout MarkdownLineContext
    ) -> AbsorbingBlocks {
        let nsSource = source as NSString
        var result = AbsorbingBlocks()
        var index = 0

        // Front matter can only open on the first line.
        if startsDocument, let frontMatter = parseFrontMatterBlocks(from: lineBlocks, source: source).first {
            result.frontMatter.append(frontMatter)
            let end = NSMaxRange(frontMatter.sourceRange)
            while index < lineBlocks.count, lineBlocks[index].sourceRange.location < end { index += 1 }
        }

        // Once one comment opener finds no `-->` after it, no later opener can.
        var commentsMayClose = true
        while index < lineBlocks.count {
            guard lineBlocks[index].kind != .blank else {
                context.followsText = false
                index += 1
                continue
            }
            let isBehindComment = !result.textBehindComments.isEmpty
                && result.textBehindComments.contains(lineBlocks[index].sourceRange.location)
            let fence = isBehindComment
                ? nil
                : settleLine(at: index, in: &lineBlocks, source: nsSource, context: &context)
            let line = lineBlocks[index]
            let followedText = context.followsText
            context.followsText = false

            if let fence {
                index = assembleFencedCode(fence, openingAt: index, in: &lineBlocks, source: source, into: &result)
                continue
            }
            if line.kind == .mathBlockDelimiter {
                index = assembleMath(openingAt: index, in: lineBlocks, source: nsSource, into: &result.math)
                continue
            }

            if commentsMayClose, line.kind != .indentedCodeBlock,
               let openingRange = htmlCommentOpeningRange(in: line, source: nsSource) {
                if let comment = assembleHTMLComment(
                    openingAt: index,
                    openingRange: openingRange,
                    in: lineBlocks,
                    source: nsSource
                ) {
                    result.htmlComments.append(comment.block)
                    index = comment.nextIndex
                    if let rest = comment.restOfLine {
                        // The comment stands between the text above it and the text behind it.
                        lineBlocks[index - 1] = comment.block
                        lineBlocks.insert(rest, at: index)
                        result.textBehindComments.insert(rest.sourceRange.location)
                    }
                    continue
                }
                commentsMayClose = false
            }

            if mayOpenHTMLBlock(line, source: nsSource),
               Self.htmlBlockOpener(nsSource.substring(with: line.sourceRange)) != nil {
                // A raw HTML block ends at the first blank line (CommonMark type 6). This is
                // intentional for `<details>`: the blank line after `<summary>` closes the block
                // so the body between the tags is reparsed as Markdown, with `</details>`
                // forming its own trailing HTML block.
                var next = index + 1
                while next < lineBlocks.count, lineBlocks[next].kind != .blank { next += 1 }
                let end = NSMaxRange(lineBlocks[next - 1].sourceRange)
                let range = NSRange(location: line.sourceRange.location, length: end - line.sourceRange.location)
                result.htmlBlocks.append(MarkdownBlock(
                    kind: .htmlBlock,
                    sourceRange: range,
                    markupRange: nil,
                    contentRange: range
                ))
                index = next
                continue
            }

            if !followedText, !isBehindComment,
               let definition = definitionOverSeveralLines(at: index, in: lineBlocks, source: nsSource) {
                result.definitions.append(definition.block)
                index = definition.nextIndex
                continue
            }

            context.followsText = line.holdsText(in: nsSource)
            index += 1
        }
        context.settle(in: nsSource)
        return result
    }

    /// Finds the end of a code block. `fence` opens it on the line at `index`, which is all of the
    /// line or the text of a list item. Returns the index of the first line below the block.
    private func assembleFencedCode(
        _ fence: MarkdownCodeFence,
        openingAt index: Int,
        in lineBlocks: inout [MarkdownBlock],
        source: String,
        into result: inout AbsorbingBlocks
    ) -> Int {
        let nsSource = source as NSString
        var opening = lineBlocks[index]
        if opening.kind != .fencedCodeDelimiter {
            // The item keeps its line and has no text of its own. Its code stands beside it.
            let item = opening
            opening = fencedCodeDelimiter(
                NSRange(location: fence.location, length: NSMaxRange(item.sourceRange) - fence.location),
                infoStart: fence.location + fence.count
            )
            lineBlocks[index] = MarkdownBlock(
                kind: item.kind,
                sourceRange: item.sourceRange,
                markupRange: item.markupRange,
                contentRange: NSRange(location: fence.location, length: 0)
            )
            result.itemFences.append(opening)
        }

        var next = index + 1
        while next < lineBlocks.count {
            let candidate = lineBlocks[next]
            // Outside of a list, the line's own kind shows whether it can close the block.
            guard candidate.kind == .fencedCodeDelimiter || fence.itemColumn > 0 && candidate.kind != .blank else {
                next += 1
                continue
            }
            if fence.isOutsideItem(candidate.sourceRange, in: nsSource) { break }
            if fence.isClosed(by: candidate.sourceRange, in: nsSource) {
                let closing = candidate.kind == .fencedCodeDelimiter
                    ? candidate
                    : fencedCodeDelimiter(candidate.sourceRange, infoStart: NSMaxRange(candidate.sourceRange))
                lineBlocks[next] = closing
                result.fencedCode.append(
                    makeFencedCodeBlock(opening: opening, closing: closing, end: nil, source: source)
                )
                return next + 1
            }
            next += 1
        }
        let end = next < lineBlocks.count ? lineBlocks[next].sourceRange.location : nil
        result.fencedCode.append(makeFencedCodeBlock(opening: opening, closing: nil, end: end, source: source))
        return next
    }

    private func assembleMath(
        openingAt index: Int,
        in lineBlocks: [MarkdownBlock],
        source: NSString,
        into blocks: inout [MarkdownBlock]
    ) -> Int {
        func trimmed(_ block: MarkdownBlock) -> String {
            source.substring(with: block.sourceRange).trimmingCharacters(in: .whitespaces)
        }
        let opening = lineBlocks[index]
        // A complete `$$…$$` line is its own single-line equation; inside an open block it is
        // content, not a closer.
        if isSingleLineMathBlock(trimmed(opening)) {
            blocks.append(makeMathBlock(opening: opening, closing: opening, source: source as String, singleLine: true))
            return index + 1
        }
        var closingIndex = index + 1
        while closingIndex < lineBlocks.count {
            let candidate = lineBlocks[closingIndex]
            if candidate.kind == .mathBlockDelimiter, !isSingleLineMathBlock(trimmed(candidate)) {
                blocks.append(makeMathBlock(
                    opening: opening,
                    closing: candidate,
                    source: source as String,
                    singleLine: false
                ))
                return closingIndex + 1
            }
            closingIndex += 1
        }
        blocks.append(makeMathBlock(opening: opening, closing: nil, source: source as String, singleLine: false))
        return lineBlocks.count
    }

    /// A comment opened on `index` and closed by the first `-->` after it (on the same line or any
    /// later one), or nil when nothing closes it: an unclosed `<!--` is ordinary text. Text behind
    /// the `-->` is not part of the comment. It comes back as a paragraph line of its own.
    private func assembleHTMLComment(
        openingAt index: Int,
        openingRange: NSRange,
        in lineBlocks: [MarkdownBlock],
        source: NSString
    ) -> (block: MarkdownBlock, nextIndex: Int, restOfLine: MarkdownBlock?)? {
        let opening = lineBlocks[index]
        var closingIndex = index
        var closingRange = htmlCommentClosingRange(
            in: opening,
            source: source,
            searchLocation: NSMaxRange(openingRange)
        )
        while closingRange == nil {
            closingIndex += 1
            guard closingIndex < lineBlocks.count else { return nil }
            closingRange = htmlCommentClosingRange(
                in: lineBlocks[closingIndex],
                source: source,
                searchLocation: lineBlocks[closingIndex].sourceRange.location
            )
        }
        guard let closingRange else { return nil }
        let lineEnd = NSMaxRange(lineBlocks[closingIndex].sourceRange)
        let restStart = NSMaxRange(closingRange)
        let rest = Self.trimmingBlanks(NSRange(location: restStart, length: lineEnd - restStart), in: source)
        let sourceEnd = rest.length > 0 ? restStart : lineEnd
        let contentStart = NSMaxRange(openingRange)
        let block = MarkdownBlock(
            kind: .htmlComment,
            sourceRange: NSRange(
                location: opening.sourceRange.location,
                length: sourceEnd - opening.sourceRange.location
            ),
            markupRange: openingRange,
            trailingMarkupRange: closingRange,
            contentRange: NSRange(location: contentStart, length: max(0, closingRange.location - contentStart))
        )
        let restOfLine = rest.length == 0
            ? nil
            : MarkdownBlock(
                kind: .paragraph,
                sourceRange: NSRange(location: restStart, length: lineEnd - restStart),
                markupRange: nil,
                contentRange: NSRange(location: rest.location, length: lineEnd - rest.location)
            )
        return (block, closingIndex + 1, restOfLine)
    }

    /// Cheap pre-check for `htmlBlockOpener`: after at most three spaces the line must start
    /// with `<`. Avoids a substring per line of the document.
    private func mayOpenHTMLBlock(_ line: MarkdownBlock, source: NSString) -> Bool {
        var location = line.sourceRange.location
        let end = NSMaxRange(line.sourceRange)
        var spaces = 0
        while location < end, source.character(at: location) == 0x20 {
            spaces += 1
            location += 1
            if spaces > 3 { return false }
        }
        return location < end && source.character(at: location) == 0x3C
    }
}

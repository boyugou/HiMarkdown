import Foundation

extension MarkdownParser {
    /// The blocks that absorb every line between an opener and a closer.
    struct AbsorbingBlocks {
        var frontMatter: [MarkdownBlock] = []
        var htmlComments: [MarkdownBlock] = []
        var htmlBlocks: [MarkdownBlock] = []
        var fencedCode: [MarkdownBlock] = []
        var math: [MarkdownBlock] = []

        var all: [MarkdownBlock] {
            frontMatter + htmlComments + htmlBlocks + fencedCode + math
        }
    }

    /// Assembles the front matter, fenced code, display math, HTML comment, and raw HTML blocks
    /// in one left-to-right pass over the lines. The first opener wins: a line that would open
    /// another kind inside an open block is content of that block, so these blocks never overlap
    /// and none is cut short by another. Resolving them one kind at a time, each excluding the
    /// kinds found before it, let a later kind's opener sit inside an earlier kind's span, or
    /// pair with a closer that belongs to somewhere else.
    func parseAbsorbingBlocks(
        from lineBlocks: [MarkdownBlock], source: String, startsDocument: Bool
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
            let line = lineBlocks[index]
            switch line.kind {
            case .fencedCodeDelimiter:
                index = assembleFencedCode(openingAt: index, in: lineBlocks, source: source, into: &result.fencedCode)
                continue
            case .mathBlockDelimiter:
                index = assembleMath(openingAt: index, in: lineBlocks, source: nsSource, into: &result.math)
                continue
            default:
                break
            }

            if commentsMayClose, let openingRange = htmlCommentOpeningRange(in: line, source: nsSource) {
                if let comment = assembleHTMLComment(
                    openingAt: index,
                    openingRange: openingRange,
                    in: lineBlocks,
                    source: nsSource
                ) {
                    result.htmlComments.append(comment.block)
                    index = comment.nextIndex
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

            index += 1
        }
        return result
    }

    private func assembleFencedCode(
        openingAt index: Int,
        in lineBlocks: [MarkdownBlock],
        source: String,
        into blocks: inout [MarkdownBlock]
    ) -> Int {
        let opening = lineBlocks[index]
        let openingMarker = fencedCodeMarker(for: opening, source: source)
        var closingIndex = index + 1
        while closingIndex < lineBlocks.count {
            let candidate = lineBlocks[closingIndex]
            if candidate.kind == .fencedCodeDelimiter,
               let openingMarker,
               let closingMarker = fencedCodeMarker(for: candidate, source: source),
               closingMarker.first == openingMarker.first,
               closingMarker.count >= openingMarker.count,
               isFencedCodeClosingDelimiter(candidate, source: source) {
                blocks.append(makeFencedCodeBlock(opening: opening, closing: candidate, source: source))
                return closingIndex + 1
            }
            closingIndex += 1
        }
        blocks.append(makeFencedCodeBlock(opening: opening, closing: nil, source: source))
        return lineBlocks.count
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
    /// later one), or nil when nothing closes it: an unclosed `<!--` is ordinary text.
    private func assembleHTMLComment(
        openingAt index: Int,
        openingRange: NSRange,
        in lineBlocks: [MarkdownBlock],
        source: NSString
    ) -> (block: MarkdownBlock, nextIndex: Int)? {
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
        let sourceEnd = NSMaxRange(lineBlocks[closingIndex].sourceRange)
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
        return (block, closingIndex + 1)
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

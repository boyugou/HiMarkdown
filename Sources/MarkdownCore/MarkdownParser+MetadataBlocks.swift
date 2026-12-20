import Foundation

extension MarkdownParser {
    func parseFrontMatterBlocks(from blocks: [MarkdownBlock], source: String) -> [MarkdownBlock] {
        guard blocks.count >= 2,
              blocks[0].sourceRange.location == 0,
              let openingDelimiter = frontMatterDelimiter(for: blocks[0], source: source) else {
            return []
        }

        for closingIndex in blocks.indices.dropFirst() {
            guard frontMatterCloses(blocks[closingIndex], opening: openingDelimiter, source: source) else {
                continue
            }
            // Empty frontmatter (no non-blank line between the delimiters) is
            // indistinguishable from two thematic breaks; preferring two `<hr>`
            // matches what users actually mean when they type `---\n\n---`.
            let hasContent = blocks[1..<closingIndex].contains { block in
                if case .blank = block.kind { return false }
                return true
            }
            guard hasContent else { return [] }
            // A BLANK line inside the candidate disqualifies it: YAML
            // metadata blocks are contiguous in practice, while a leading
            // `---` meant as a thematic break is followed by prose that
            // almost always blanks before any later `---` — without this, a
            // document opening with an `<hr>` swallows its first sections as
            // raw metadata instead.
            let containsBlank = blocks[1..<closingIndex].contains { block in
                if case .blank = block.kind { return true }
                return false
            }
            guard !containsBlank else { return [] }

            let opening = blocks[0]
            let closing = blocks[closingIndex]
            let contentStart = opening.sourceRange.location + opening.sourceRange.length + lineBreakLength(
                after: opening.sourceRange,
                in: source
            )
            let contentEnd = max(
                contentStart,
                closing.sourceRange.location - lineBreakLength(before: closing.sourceRange.location, in: source)
            )
            let blockEnd = closing.sourceRange.location + closing.sourceRange.length

            return [
                MarkdownBlock(
                    kind: .frontMatter,
                    sourceRange: NSRange(location: 0, length: blockEnd),
                    markupRange: opening.sourceRange,
                    trailingMarkupRange: closing.sourceRange,
                    contentRange: NSRange(location: contentStart, length: max(0, contentEnd - contentStart))
                )
            ]
        }

        return []
    }

    /// Block-level HTML element names whose opening line starts a raw HTML block.
    /// Curated to structural, semantic, table, list, and media elements; script,
    /// style, iframe, form, and other executable/interactive elements are
    /// deliberately excluded so they stay escaped as paragraph text.
    public static let htmlBlockTags: Set<String> = [
        "details", "summary", "div", "section", "article", "aside", "nav",
        "header", "footer", "main", "figure", "figcaption", "table", "thead",
        "tbody", "tfoot", "tr", "td", "th", "caption", "colgroup", "col",
        "ul", "ol", "li", "dl", "dt", "dd", "blockquote", "pre", "hr",
        "h1", "h2", "h3", "h4", "h5", "h6", "p", "center", "picture",
        "source", "img", "video", "audio"
    ]

    /// Parses a line that begins a raw HTML block — up to three leading spaces,
    /// then `<` (optionally `</`), an allow-listed tag name, then `>`, `/`,
    /// whitespace, or end of line — returning the lowercased tag name and
    /// whether it is a closing tag (`</tag>`). Returns `nil` when the line is
    /// not such a tag.
    package static func htmlBlockOpener(_ line: String) -> (tag: String, isClosing: Bool)? {
        var chars = Substring(line)
        var leadingSpaces = 0
        while let c = chars.first, c == " " {
            leadingSpaces += 1
            if leadingSpaces > 3 { return nil }
            chars = chars.dropFirst()
        }
        guard chars.first == "<" else { return nil }
        chars = chars.dropFirst()
        var isClosing = false
        if chars.first == "/" { isClosing = true; chars = chars.dropFirst() }
        var name = ""
        while let c = chars.first, c.isLetter || (!name.isEmpty && c.isNumber) {
            name.append(c)
            chars = chars.dropFirst()
        }
        guard !name.isEmpty, Self.htmlBlockTags.contains(name.lowercased()) else { return nil }
        if let after = chars.first, !(after == ">" || after == "/" || after == " " || after == "\t") {
            return nil
        }
        return (name.lowercased(), isClosing)
    }

    /// Classifies a line as a `[toc]` table-of-contents directive.
    ///
    /// Recognizes a line whose trimmed, lowercased content equals exactly
    /// `[toc]` (case-insensitive, surrounding whitespace allowed). Any
    /// trailing content or non-leading position makes the line a plain
    /// paragraph instead. Returns `nil` when the line is not a TOC directive.
    func parseTableOfContents(line: String, lineRange: NSRange) -> MarkdownBlock? {
        guard Self.isTableOfContentsDirectiveLine(line) else { return nil }
        return MarkdownBlock(
            kind: .tableOfContents,
            sourceRange: lineRange,
            markupRange: lineRange,
            contentRange: lineRange
        )
    }

    /// Whether this bare line requests a generated table of contents.
    public static func isTableOfContentsDirectiveLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces).lowercased()
        return trimmed == "[toc]" || trimmed == "[[_toc_]]"
    }

    private func frontMatterDelimiter(for block: MarkdownBlock, source: String) -> String? {
        let line = (source as NSString).substring(with: block.sourceRange)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        switch trimmed {
        case "---", "+++": return trimmed
        default: return nil
        }
    }

    /// Whether `block` is a valid closing delimiter for a front-matter block
    /// opened with `opening`. A YAML block (`---`) may also be closed by the
    /// YAML document-end marker `...`; a TOML block (`+++`) closes only on
    /// `+++`.
    private func frontMatterCloses(_ block: MarkdownBlock, opening: String, source: String) -> Bool {
        let trimmed = (source as NSString).substring(with: block.sourceRange).trimmingCharacters(in: .whitespaces)
        if opening == "---" {
            return trimmed == "---" || trimmed == "..."
        }
        return trimmed == opening
    }

    func htmlCommentOpeningRange(in block: MarkdownBlock, source: NSString) -> NSRange? {
        // Allocation-free scan: find the first non-whitespace character in the
        // block's source range and check whether `<!--` begins there. Avoids a
        // substring + trim per block, which is significant on long documents.
        let start = block.sourceRange.location
        let end = start + block.sourceRange.length
        var index = start
        while index < end {
            let unit = source.character(at: index)
            if unit == 0x20 || unit == 0x09 { index += 1; continue }
            break
        }
        guard index + 4 <= end,
              source.character(at: index) == 0x3C,      // <
              source.character(at: index + 1) == 0x21,  // !
              source.character(at: index + 2) == 0x2D,  // -
              source.character(at: index + 3) == 0x2D   // -
        else {
            return nil
        }
        return NSRange(location: index, length: 4)
    }

    func htmlCommentClosingRange(in block: MarkdownBlock, source: NSString, searchLocation: Int) -> NSRange? {
        let searchStart = max(
            block.sourceRange.location,
            min(searchLocation, block.sourceRange.location + block.sourceRange.length)
        )
        let searchRange = NSRange(
            location: searchStart,
            length: block.sourceRange.location + block.sourceRange.length - searchStart
        )
        let markerRange = source.range(of: "-->", range: searchRange)
        return markerRange.location == NSNotFound ? nil : markerRange
    }
}

import Foundation

extension MarkdownParser {
    // MARK: - Shared helpers (internal: also used by span parsing)

    func leadingMarkdownIndentLength(in line: String) -> Int {
        var length = 0
        for character in line {
            // U+FEFF (BOM / zero-width no-break space) is treated as whitespace
            // so a file saved with a UTF-8 BOM still parses its first heading.
            if character == " " || character == "\t" || character == "\u{FEFF}" {
                length += 1
            } else {
                break
            }
        }
        return length
    }

    /// Packs an `NSRange` into a hashable key for exact-match set membership.
    /// Locations and lengths in a Markdown document fit comfortably in 32 bits.
    func rangeKey(_ range: NSRange) -> Int64 {
        (Int64(range.location) << 32) | Int64(range.length)
    }

    // MARK: - Block parsing

    func parseBlocks(_ source: String) -> [MarkdownBlock] {
        var context = MarkdownLineContext()
        return parseBlocks(source, startsDocument: true, context: &context)
    }

    /// `startsDocument` is false for lines out of the middle of a document, where `---` opens no
    /// front matter. `context` is what the text above them hands down, and afterwards what they hand on.
    func parseBlocks(
        _ source: String, startsDocument: Bool, context: inout MarkdownLineContext
    ) -> [MarkdownBlock] {
        let nsSource = source as NSString
        var lineBlocks = lineBlocks(of: source)
        let absorbing = parseAbsorbingBlocks(
            from: &lineBlocks, source: source, startsDocument: startsDocument, context: &context
        )
        let containers = absorbing.all
        // Use the same boundaries for setext and filtering. Otherwise a heading
        // can absorb a comment and be dropped along with it, leaving unstyled lines.
        let containerIndex = MarkdownRangeOverlapIndex(containers.map(\.sourceRange))
        // A table claims its rows first. A row can stand above `---` or start with a colon, and
        // takes up a whole line.
        let tableBlocks = parseTableBlocks(
            from: lineBlocks.lazy.filter {
                !containerIndex.intersects($0.sourceRange)
                    && !absorbing.textBehindComments.contains($0.sourceRange.location)
            }.map(\.withoutDefinitionMarker),
            source: source
        )
        let tableRangeKeys = Set(tableBlocks.map { rangeKey($0.sourceRange) })
        let headingBoundaries = tableBlocks.isEmpty
            ? containerIndex
            : MarkdownRangeOverlapIndex((containers + tableBlocks).map(\.sourceRange))
        let setextBlocks = parseSetextHeadings(from: lineBlocks, source: source, excluding: headingBoundaries)
        // A setext heading or a table row cannot also become a definition term.
        let definitionBlocks = parseDefinitionLists(from: setextBlocks) { tableRangeKeys.contains(rangeKey($0)) }
        let retainedDelimiterKeys = retainedFencedCodeDelimiterKeys(for: absorbing.fencedCode)
        let itemFenceStarts = Set(absorbing.itemFences.map(\.sourceRange.location))
        let blocks = definitionBlocks.filter { block in
            guard containerIndex.intersects(block.sourceRange) else { return true }
            // A list item stays although fenced code begins on its line.
            return retainedDelimiterKeys.contains(rangeKey(block.sourceRange))
                || block.contentRange.length == 0 && itemFenceStarts.contains(block.contentRange.location)
        }

        let nonTableBlocks = blocks.filter { block in
            !tableRangeKeys.contains(rangeKey(block.sourceRange))
                && block.kind != .mathBlockDelimiter
        }

        // The containers separate quotes that do not touch, so the search for code in quotes needs them.
        let codeLines = quotedCodeLines(in: nonTableBlocks + containers + tableBlocks, source: nsSource)
        let quoteAwareBlocks = codeLines.isEmpty
            ? nonTableBlocks
            : nonTableBlocks.map { block in
                codeLines.contains(block.sourceRange.location) ? block.withQuotedCode([block.sourceRange]) : block
            }
        let alertBlocks = parseAlertBlocks(from: quoteAwareBlocks, source: source)
        let alertIndex = MarkdownRangeOverlapIndex(alertBlocks.map(\.sourceRange))
        let nonAlertBlocks = quoteAwareBlocks.filter { !alertIndex.intersects($0.sourceRange) }

        return nonAlertBlocks + containers + tableBlocks + alertBlocks
    }

    /// One block for each line, from the line alone.
    func lineBlocks(of source: String) -> [MarkdownBlock] {
        let nsSource = source as NSString
        return SourceLineIndex(source).lines.map { line in
            parseBlock(line: nsSource.substring(with: line.contentRange), lineRange: line.contentRange)
        }
    }

    private func retainedFencedCodeDelimiterKeys(for blocks: [MarkdownBlock]) -> Set<Int64> {
        var keys: Set<Int64> = []
        for block in blocks {
            guard case .fencedCodeBlock = block.kind else { continue }
            if let markupRange = block.markupRange {
                keys.insert(rangeKey(markupRange))
            }
            if let trailingMarkupRange = block.trailingMarkupRange {
                keys.insert(rangeKey(trailingMarkupRange))
            }
        }
        return keys
    }

    func parseBlock(line: String, lineRange: NSRange) -> MarkdownBlock {
        // A line of zero length OR containing only spaces and tabs is a blank
        // line per CommonMark: it separates paragraphs even when not literally
        // empty. Hard-line-break trailing spaces live on content-bearing lines
        // and are handled separately by the inline span parser.
        if line.allSatisfy({ $0 == " " || $0 == "\t" }) {
            return MarkdownBlock(kind: .blank, sourceRange: lineRange, markupRange: nil, contentRange: lineRange)
        }

        // Fast path: a line indented 3 or fewer columns whose first significant
        // byte is not a block-markup leader cannot be any non-paragraph block
        // (headings, quotes, lists, fences, math, footnotes, references all
        // begin with a specific ASCII leader, and indented code needs >= 4
        // leading spaces). Returning early skips ~12 per-line sub-parser scans,
        // which dominate parsing on prose-heavy documents. Table rows, HTML
        // comments, and setext underlines are recognized later from paragraph
        // blocks, so classifying those leaders as paragraph here is correct.
        if let kind = fastParagraphClassification(line) {
            return MarkdownBlock(kind: kind, sourceRange: lineRange, markupRange: nil, contentRange: lineRange)
        }

        if let mathDelimiter = parseMathBlockDelimiter(line: line, lineRange: lineRange) { return mathDelimiter }
        if let heading = parseHeading(line: line, lineRange: lineRange) { return heading }
        if let blockquote = parseBlockquote(line: line, lineRange: lineRange) { return blockquote }

        if isThematicBreakLine(line) {
            return MarkdownBlock(
                kind: .thematicBreak,
                sourceRange: lineRange,
                markupRange: lineRange,
                contentRange: lineRange
            )
        }

        if let listItem = parseListItem(line: line, lineRange: lineRange) { return listItem }
        if let fencedCodeDelimiter = parseFencedCodeDelimiter(line: line, lineRange: lineRange) {
            return fencedCodeDelimiter
        }
        if let indentedCodeBlock = parseIndentedCodeBlock(line: line, lineRange: lineRange) { return indentedCodeBlock }

        if syntaxOptions.footnotes, let footnoteBlock = parseFootnoteDefinition(line: line, lineRange: lineRange) {
            return footnoteBlock
        }

        if let tableOfContents = parseTableOfContents(line: line, lineRange: lineRange) { return tableOfContents }
        if let definitionDescription = parseDefinitionDescription(line: line, lineRange: lineRange) {
            return definitionDescription
        }

        if referenceDefinitionMarker(from: line) {
            return MarkdownBlock(
                kind: .referenceDefinition,
                sourceRange: lineRange,
                markupRange: lineRange,
                contentRange: lineRange
            )
        }

        return MarkdownBlock(kind: .paragraph, sourceRange: lineRange, markupRange: nil, contentRange: lineRange)
    }

    /// Returns `.paragraph` when a cheap UTF-8 scan proves the line cannot be
    /// any markup-led block, or `nil` when the full classifier must run.
    ///
    /// A block-markup leader is one of `# > - * + _` `` ` `` `~ $ [` or an
    /// ASCII digit (ordered list). Indented code blocks need 4+ leading spaces
    /// or tabs, so a line indented 3 or fewer columns with a non-leader first
    /// byte is unambiguously a paragraph.
    private func fastParagraphClassification(_ line: String) -> MarkdownBlock.Kind? {
        var indent = 0
        var firstByte: UInt8?
        // A leading UTF-8 BOM (EF BB BF) at line start should be treated as
        // whitespace so a BOM-prefixed first heading still classifies.
        let bytes = line.utf8
        let bomLength = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        for byte in bytes.dropFirst(bomLength) {
            // A leading tab counts as four columns per CommonMark, so any tab
            // in the leading whitespace makes the line a candidate for an
            // indented code block; defer to the full classifier.
            if byte == 0x09 { return nil }
            if byte == 0x20 {
                indent += 1
                if indent >= 4 { return nil }  // could be indented code
                continue
            }
            firstByte = byte
            break
        }

        guard let firstByte else { return nil }  // whitespace-only: let full logic decide

        switch firstByte {
        case 0x23, // #
             0x3E, // >
             0x2D, // -
             0x2A, // *
             0x2B, // +
             0x5F, // _
             0x60, // `
             0x7E, // ~
             0x24, // $
             0x5B, // [
             0x3A, // : (definition description marker)
             0x30...0x39: // 0-9
            return nil
        default:
            return .paragraph
        }
    }

    public func lineBreakLength(after range: NSRange, in source: String) -> Int {
        let nsSource = source as NSString
        let nextLocation = range.location + range.length
        guard nextLocation < nsSource.length else { return 0 }
        let nextCharacter = nsSource.substring(with: NSRange(location: nextLocation, length: 1))
        if nextCharacter == "\n" { return 1 }
        if nextCharacter == "\r" {
            guard nextLocation + 1 < nsSource.length else { return 1 }
            let followingCharacter = nsSource.substring(with: NSRange(location: nextLocation + 1, length: 1))
            return followingCharacter == "\n" ? 2 : 1
        }
        return 0
    }

    public func lineBreakLength(before location: Int, in source: String) -> Int {
        let nsSource = source as NSString
        guard location > 0, location <= nsSource.length else { return 0 }
        let previousCharacter = nsSource.substring(with: NSRange(location: location - 1, length: 1))
        if previousCharacter == "\n" {
            guard location > 1 else { return 1 }
            let characterBeforePrevious = nsSource.substring(with: NSRange(location: location - 2, length: 1))
            return characterBeforePrevious == "\r" ? 2 : 1
        }
        if previousCharacter == "\r" { return 1 }
        return 0
    }

    func isHorizontalWhitespace(_ character: Character) -> Bool {
        character == " " || character == "\t"
    }

    /// UTF-16 overload so `NSString`-scanning callers compare `character(at:)`
    /// units directly instead of allocating a one-character `String` per probe.
    func isHorizontalWhitespace(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x09
    }

    public func isThematicBreakLine(_ line: String) -> Bool {
        let indentationLength = leadingMarkdownIndentLength(in: line)
        guard indentationLength <= 3 else { return false }
        let contentStart = line.index(line.startIndex, offsetBy: indentationLength)
        let trimmed = line[contentStart...].trimmingCharacters(in: .whitespaces)
        let markers = trimmed.filter { $0 != " " && $0 != "\t" }
        guard markers.count >= 3 else { return false }
        return markers.allSatisfy { $0 == "-" } ||
            markers.allSatisfy { $0 == "*" } ||
            markers.allSatisfy { $0 == "_" }
    }

    private func parseIndentedCodeBlock(line: String, lineRange: NSRange) -> MarkdownBlock? {
        // A leading tab equates to four columns of indentation per CommonMark,
        // so a single tab opens an indented code block; the tab itself is the
        // markup and the rest of the line is content.
        if line.first == "\t" {
            return MarkdownBlock(
                kind: .indentedCodeBlock,
                sourceRange: lineRange,
                markupRange: NSRange(location: lineRange.location, length: 1),
                contentRange: NSRange(location: lineRange.location + 1, length: max(0, lineRange.length - 1))
            )
        }
        guard leadingMarkdownIndentLength(in: line) >= 4 else { return nil }
        return MarkdownBlock(
            kind: .indentedCodeBlock,
            sourceRange: lineRange,
            markupRange: NSRange(location: lineRange.location, length: 4),
            contentRange: NSRange(location: lineRange.location + 4, length: max(0, lineRange.length - 4))
        )
    }

    // Returns true if the line looks like a reference definition (used to classify block kind).
    private func referenceDefinitionMarker(from line: String) -> Bool {
        referenceDefinition(from: line) != nil
    }
}

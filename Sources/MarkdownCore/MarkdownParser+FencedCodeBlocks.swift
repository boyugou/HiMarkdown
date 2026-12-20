import Foundation

extension MarkdownParser {
    func parseFencedCodeDelimiter(line: String, lineRange: NSRange) -> MarkdownBlock? {
        guard let opener = MarkdownParser.fenceOpener(inLine: line) else { return nil }
        let indentationLength = leadingMarkdownIndentLength(in: line)
        let contentStartOffset = indentationLength + opener.count
        return MarkdownBlock(
            kind: .fencedCodeDelimiter,
            sourceRange: lineRange,
            markupRange: lineRange,
            contentRange: NSRange(
                location: lineRange.location + min(contentStartOffset, lineRange.length),
                length: max(0, lineRange.length - contentStartOffset)
            )
        )
    }

    /// Whether `line` opens a fenced code block: at most 3 columns of leading
    /// indentation, then a run of 3+ backticks or tildes. A backtick run's
    /// info string (the rest of the line) may not itself contain a backtick —
    /// otherwise inline code in prose could be mis-recognized as a fence
    /// opener; tilde fences have no such restriction. Operates on a bare line
    /// with no `MarkdownBlock`/source-range context, for callers checking an
    /// already-extracted line of text rather than parsing a full document
    /// (e.g. a list item's stripped continuation, `MarkdownHTMLExporter+ListRender`).
    public static func fenceOpener(inLine line: String) -> (marker: Character, count: Int)? {
        var indentationLength = 0
        for character in line {
            if character == " " || character == "\t" || character == "\u{FEFF}" { indentationLength += 1 }
            else { break }
        }
        guard indentationLength <= 3 else { return nil }
        let markerStart = line.index(line.startIndex, offsetBy: indentationLength)
        // A whitespace-only line has its marker index at endIndex; bail before
        // subscripting so a blank/indent-only line cannot trap.
        guard markerStart < line.endIndex else { return nil }
        let markerCharacter = line[markerStart]
        guard markerCharacter == "`" || markerCharacter == "~" else { return nil }
        let delimiter = line[markerStart...].prefix { $0 == markerCharacter }
        guard delimiter.count >= 3 else { return nil }
        if markerCharacter == "`" {
            let infoStart = line.index(markerStart, offsetBy: delimiter.count)
            if line[infoStart...].contains("`") { return nil }
        }
        return (markerCharacter, delimiter.count)
    }

    /// Whether `line` closes a fence opened with `opener`: at most 3 columns
    /// of indentation, the same marker character, a run at least as long as
    /// the opener's, and nothing but trailing whitespace after it.
    public static func isFenceCloser(_ line: String, forOpener opener: (marker: Character, count: Int)) -> Bool {
        var indentationLength = 0
        for character in line {
            if character == " " || character == "\t" || character == "\u{FEFF}" { indentationLength += 1 }
            else { break }
        }
        guard indentationLength <= 3 else { return false }
        let markerStart = line.index(line.startIndex, offsetBy: indentationLength)
        guard markerStart < line.endIndex else { return false }
        guard line[markerStart] == opener.marker else { return false }
        let delimiter = line[markerStart...].prefix { $0 == opener.marker }
        guard delimiter.count >= opener.count else { return false }
        let afterDelimiter = line.index(markerStart, offsetBy: delimiter.count)
        return line[afterDelimiter...].allSatisfy { $0 == " " || $0 == "\t" }
    }

    func makeFencedCodeBlock(opening: MarkdownBlock, closing: MarkdownBlock?, source: String) -> MarkdownBlock {
        let language = fenceLanguage(for: opening, source: source)
        let contentStart = opening.sourceRange.location + opening.sourceRange.length + lineBreakLength(
            after: opening.sourceRange,
            in: source
        )
        let closingStart = closing?.sourceRange.location ?? (source as NSString).length
        let contentEnd = max(contentStart, closingStart - lineBreakLength(before: closingStart, in: source))
        let contentLength = max(0, contentEnd - contentStart)
        let blockEnd = if let closing {
            closing.sourceRange.location + closing.sourceRange.length
        } else {
            contentEnd
        }

        return MarkdownBlock(
            kind: .fencedCodeBlock(language: language),
            sourceRange: NSRange(
                location: opening.sourceRange.location,
                length: max(0, blockEnd - opening.sourceRange.location)
            ),
            markupRange: opening.sourceRange,
            trailingMarkupRange: closing?.sourceRange,
            contentRange: NSRange(location: contentStart, length: contentLength)
        )
    }

    private func fenceLanguage(for block: MarkdownBlock, source: String) -> String? {
        // Per CommonMark the info string is everything after the opening fence,
        // but only the first word names the language; the remainder is
        // arbitrary metadata. Highlighters such as Rouge / Prism look only at
        // the leading token, so we strip the rest here too — otherwise it
        // ends up inside the `class="language-…"` attribute on export.
        let info = (source as NSString).substring(with: block.contentRange).trimmingCharacters(in: .whitespaces)
        let firstToken = info.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        return firstToken.isEmpty ? nil : firstToken
    }

    func fencedCodeMarker(for block: MarkdownBlock, source: String) -> String? {
        let line = (source as NSString).substring(with: block.sourceRange)
        let indentationLength = leadingMarkdownIndentLength(in: line)
        guard indentationLength <= 3 else { return nil }
        let markerStart = line.index(line.startIndex, offsetBy: indentationLength)
        guard markerStart < line.endIndex else { return nil }
        let markerCharacter = line[markerStart]
        guard markerCharacter == "`" || markerCharacter == "~" else { return nil }
        let marker = line[markerStart...].prefix { $0 == markerCharacter }
        return String(marker)
    }

    func isFencedCodeClosingDelimiter(_ block: MarkdownBlock, source: String) -> Bool {
        let suffix = (source as NSString).substring(with: block.contentRange)
        return suffix.allSatisfy { $0 == " " || $0 == "\t" }
    }
}

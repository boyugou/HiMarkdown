import Foundation

/// These scanners stop at a line ending. `multiLineInlineSpans` finds the
/// elements that wrap within a paragraph, so an element without its closing tag
/// never reaches into another block.
extension MarkdownParser {
    /// Matches `<u>…</u>` and creates `.htmlUnderline` spans.
    func parseHTMLUnderlineSpans(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(#"<u>([^<\n]+)</u>"#) else { return [] }
        let range = NSRange(location: 0, length: (source as NSString).length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isEscaped(location: match.range.location, in: source) else { return nil }
            return MarkdownSpan(
                kind: .htmlUnderline,
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: 3),
                contentRange: match.range(at: 1),
                closingMarkupRange: NSRange(location: match.range.location + match.range.length - 4, length: 4)
            )
        }
    }

    /// Matches `<ruby>BASE<rt>READING</rt></ruby>` and creates `.ruby` spans.
    /// `contentRange` is BASE (the annotated text); the reading is captured in
    /// the span kind so the renderer can draw it above the base. BASE and
    /// READING are matched non-greedily and may not contain a nested `<`, which
    /// keeps a malformed or nested tag from being swallowed.
    func parseHTMLRubySpans(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(#"<ruby>([^<\n]+)<rt>([^<\n]*)</rt></ruby>"#) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isEscaped(location: match.range.location, in: source) else { return nil }
            let baseRange = match.range(at: 1)
            let readingRange = match.range(at: 2)
            let opening = NSRange(location: match.range.location, length: baseRange.location - match.range.location)
            let closing = NSRange(
                location: NSMaxRange(baseRange),
                length: NSMaxRange(match.range) - NSMaxRange(baseRange)
            )
            return MarkdownSpan(
                kind: .ruby(reading: nsSource.substring(with: readingRange)),
                sourceRange: match.range,
                openingMarkupRange: opening,
                contentRange: baseRange,
                closingMarkupRange: closing
            )
        }
    }

    /// Paired inline HTML tags from a curated allow-list, e.g. `<kbd>S</kbd>`.
    /// The allow-list keeps the export safe (only these element names are
    /// emitted verbatim) and the tag is lowercased so `<KBD>` and `<kbd>` are
    /// equivalent.
    func parseHTMLInlineTagSpans(_ source: String) -> [MarkdownSpan] {
        let allowed = "kbd|mark|sub|sup|ins|samp"
        guard let regex = MarkdownRegexCache.regex(
            "<(\(allowed))>([^\\n]*?)</\\1>",
            options: .caseInsensitive
        ) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isEscaped(location: match.range.location, in: source) else { return nil }
            let tag = nsSource.substring(with: match.range(at: 1)).lowercased()
            let openLength = match.range(at: 1).length + 2   // `<` + tag + `>`
            let closeLength = match.range(at: 1).length + 3   // `</` + tag + `>`
            return MarkdownSpan(
                kind: .htmlInlineTag(tag: tag),
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: openLength),
                contentRange: match.range(at: 2),
                closingMarkupRange: NSRange(location: NSMaxRange(match.range) - closeLength, length: closeLength)
            )
        }
    }
}

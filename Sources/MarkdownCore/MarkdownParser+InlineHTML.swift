import Foundation

/// These scanners stop at a line ending. `multiLineInlineSpans` finds the
/// elements that wrap within a paragraph, so an element without its closing tag
/// never reaches into another block.
extension MarkdownParser {
    /// Matches `<u>…</u>`, which may contain other tags, and creates `.htmlUnderline` spans.
    func parseHTMLUnderlineSpans(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(#"<u>((?:(?!</?u>)[^\n])+)</u>"#) else { return [] }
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
    /// equivalent. Elements can contain each other. A closing tag ends the
    /// nearest open element of its name and drops those opened inside it.
    ///
    /// This is one pass over the tags. A search for the closing tag of every
    /// opening one would take minutes for a long line of unclosed tags.
    func parseHTMLInlineTagSpans(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(
            #"\n|<(/?)(kbd|mark|sub|sup|ins|samp)>"#, options: .caseInsensitive
        ) else { return [] }
        let nsSource = source as NSString
        var spans: [MarkdownSpan] = []
        var open: [(tag: String, range: NSRange)] = []
        var openCount: [String: Int] = [:]
        for match in regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length)) {
            guard match.range(at: 2).location != NSNotFound else {
                open.removeAll(keepingCapacity: true)
                openCount.removeAll(keepingCapacity: true)
                continue
            }
            let tag = nsSource.substring(with: match.range(at: 2)).lowercased()
            if match.range(at: 1).length == 0 {
                guard !isEscaped(location: match.range.location, in: nsSource) else { continue }
                open.append((tag, match.range))
                openCount[tag, default: 0] += 1
                continue
            }
            guard openCount[tag, default: 0] > 0 else { continue }
            while let element = open.popLast() {
                openCount[element.tag, default: 0] -= 1
                guard element.tag == tag else { continue }
                let start = NSMaxRange(element.range)
                spans.append(MarkdownSpan(
                    kind: .htmlInlineTag(tag: tag),
                    sourceRange: NSRange(
                        location: element.range.location, length: NSMaxRange(match.range) - element.range.location
                    ),
                    openingMarkupRange: element.range,
                    contentRange: NSRange(location: start, length: match.range.location - start),
                    closingMarkupRange: match.range
                ))
                break
            }
        }
        return Self.limitingDepth(of: spans)
    }

    /// Tags below this depth stay as text, so that drawing and export do not
    /// apply thousands of formats to the same characters.
    private static let maximumInlineTagDepth = 16

    private static func limitingDepth(of spans: [MarkdownSpan]) -> [MarkdownSpan] {
        guard spans.count > maximumInlineTagDepth else { return spans }
        var ends: [Int] = []
        return spans.sorted { $0.sourceRange.location < $1.sourceRange.location }.filter { span in
            while let end = ends.last, end <= span.sourceRange.location { ends.removeLast() }
            ends.append(NSMaxRange(span.sourceRange))
            return ends.count <= maximumInlineTagDepth
        }
    }
}

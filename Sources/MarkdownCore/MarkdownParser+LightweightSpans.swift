import Foundation

extension MarkdownParser {
    /// Everything that is written like one, also in code.
    public func parseWikilinks(_ source: String) -> [MarkdownSpan] {
        // The line before the label needs a backslash in a table.
        guard let regex = MarkdownRegexCache.regex(#"\[\[([^\[\]\n|]+?)(?:\\?\|([^\[\]\n]+))?\]\]"#) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).map { match in
            let targetRange = match.range(at: 1)
            let displayRange = match.range(at: 2)
            // Trim whitespace around target and alias so `[[ Page | Label ]]`
            // links to `Page` with display text `Label` rather than spaces.
            let target = nsSource.substring(with: targetRange).trimmingCharacters(in: .whitespaces)
            let hasDisplay = displayRange.location != NSNotFound
            let displayText = (hasDisplay
                ? nsSource.substring(with: displayRange)
                : nsSource.substring(with: targetRange))
                .trimmingCharacters(in: .whitespaces)
            let contentRange = hasDisplay ? displayRange : targetRange
            return MarkdownSpan(
                kind: .wikilink(target: target, displayText: displayText),
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: 2),
                contentRange: contentRange,
                closingMarkupRange: NSRange(location: match.range.location + match.range.length - 2, length: 2)
            )
        }.filterUnescapedOpeningMarkup(in: nsSource, parser: self)
    }

    func parseHashtags(_ source: String) -> [MarkdownSpan] {
        // The `&` exclusion keeps `#` inside a hex HTML entity (`&#x2014;`) from
        // being read as a hashtag. The tag name starts with a Unicode letter
        // and continues with letters, digits, `_`, `/`, or `-`, so CJK and
        // other non-ASCII tags (`#中文`, `#日本語`) are recognized.
        guard let regex = MarkdownRegexCache.regex(#"(?<![\w/&])#(\p{L}[\p{L}\p{N}_/-]*)"#) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            let location = match.range.location
            if isEscaped(location: location, in: source) { return nil }
            let atLineStart: Bool
            if location == 0 {
                atLineStart = true
            } else {
                let prev = nsSource.substring(with: NSRange(location: location - 1, length: 1))
                atLineStart = (prev == "\n" || prev == "\r")
            }
            if atLineStart {
                let afterHash = location + 1
                if afterHash < nsSource.length {
                    let next = nsSource.substring(with: NSRange(location: afterHash, length: 1))
                    if next == " " { return nil }
                }
            }
            let nameRange = match.range(at: 1)
            let name = nsSource.substring(with: nameRange)
            return MarkdownSpan(
                kind: .hashtag(name: name),
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: 1),
                contentRange: nameRange,
                closingMarkupRange: NSRange(location: match.range.location + match.range.length, length: 0)
            )
        }
    }

    func parseEmojiShortcodes(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(#":([a-z0-9_+-]+):"#, options: [.caseInsensitive]) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isEscaped(location: match.range.location, in: source) else { return nil }
            let nameRange = match.range(at: 1)
            let name = nsSource.substring(with: nameRange)
            guard EmojiShortcodes.emoji(for: name.lowercased()) != nil else { return nil }
            return MarkdownSpan(
                kind: .emoji(name: name),
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: 1),
                contentRange: nameRange,
                closingMarkupRange: NSRange(location: match.range.location + match.range.length - 1, length: 1)
            )
        }
    }

    func parseFootnoteReferences(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(Self.footnoteMarkerPattern) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isEscaped(location: match.range.location, in: source) else { return nil }
            let labelRange = match.range(at: 1)
            let label = nsSource.substring(with: labelRange)
            return MarkdownSpan(
                kind: .footnoteReference(label: label),
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: 2),
                contentRange: labelRange,
                closingMarkupRange: NSRange(location: match.range.location + match.range.length - 1, length: 1)
            )
        }
    }
}

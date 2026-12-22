import Foundation

extension MarkdownParser {
    /// Scripts that are written without a space beside a web or mail address: `访问https://a.b`.
    private static let unspacedScripts = #"\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}\p{Lao}\p{Khmer}\p{Myanmar}"#
    /// Fullwidth and typographic punctuation, which ends an address: `https://a.b，然后`, `“https://a.b”`.
    private static let closingPunctuation =
        #"\x{2014}\x{2018}\x{2019}\x{201C}\x{201D}\x{2026}\x{3000}-\x{3004}\x{3008}-\x{3020}\x{FF01}-\x{FF0F}\x{FF1A}-\x{FF20}\x{FF3B}-\x{FF40}\x{FF5B}-\x{FF65}"#

    func parseAutolinks(_ source: String) -> [MarkdownSpan] {
        parseURIAutolinks(source) + parseEmailAutolinks(source)
    }

    func parseBareURLLinks(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(
            "(?<![\\p{L}\\p{N}_<&&[^\(Self.unspacedScripts)]])https?://[^\\s<>\\[\\]\(Self.closingPunctuation)]+",
            options: [.caseInsensitive]
        ) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isMarkdownDestinationStart(match.range.location, in: nsSource) else { return nil }
            let sourceRange = trimmedBareURLRange(match.range, in: nsSource)
            guard sourceRange.length > 0 else { return nil }
            let destination = nsSource.substring(with: sourceRange)
            return MarkdownSpan(
                kind: .link(destination: destination, title: nil),
                sourceRange: sourceRange,
                openingMarkupRange: NSRange(location: sourceRange.location, length: 0),
                contentRange: sourceRange,
                closingMarkupRange: NSRange(location: sourceRange.location + sourceRange.length, length: 0)
            )
        }
    }

    /// Autolinks bare `www.` URLs that omit a scheme (a common Markdown extension, e.g.
    /// `www.google.com`). The link text stays the matched run, but the
    /// destination is prefixed with `http://` so it is a usable URL. A `www.`
    /// run inside an `https://www...` URL is dropped by span deduplication,
    /// since the scheme-qualified span fully contains it.
    func parseWWWAutolinks(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(
            "(?<![\\p{L}\\p{N}_/@.:\\-&&[^\(Self.unspacedScripts)]])www\\.[^\\s<>\\[\\]\(Self.closingPunctuation)]+",
            options: [.caseInsensitive]
        ) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isMarkdownDestinationStart(match.range.location, in: nsSource) else { return nil }
            let sourceRange = trimmedBareURLRange(match.range, in: nsSource)
            guard sourceRange.length > 0 else { return nil }
            let text = nsSource.substring(with: sourceRange)
            return MarkdownSpan(
                kind: .link(destination: "http://" + text, title: nil),
                sourceRange: sourceRange,
                openingMarkupRange: NSRange(location: sourceRange.location, length: 0),
                contentRange: sourceRange,
                closingMarkupRange: NSRange(location: sourceRange.location + sourceRange.length, length: 0)
            )
        }
    }

    /// Autolinks bare email addresses without angle brackets (a common Markdown extension,
    /// e.g. `name@example.com`), linking them with a `mailto:` destination. The
    /// pattern is conservative: it requires a `local@domain.tld` shape and a
    /// boundary before the local part to avoid matching mentions, paths, or
    /// text inside a larger URL/email.
    func parseBareEmailAutolinks(_ source: String) -> [MarkdownSpan] {
        let nsSource = source as NSString
        // An email needs an `@`; skip the whole-source regex scan without one.
        guard nsSource.range(of: "@").location != NSNotFound else { return [] }
        let spaced = "&&[^\(Self.unspacedScripts)]"
        guard let regex = MarkdownRegexCache.regex(
            "(?<![\\p{L}\\p{N}_.+/@<\\-\(spaced)])[\\p{L}\\p{N}._%+\\-\(spaced)]+"
                + "@[\\p{L}\\p{N}.\\-\(spaced)]+\\.[\\p{L}\\p{N}\\-\(spaced)]{2,}",
            options: [.caseInsensitive]
        ) else { return [] }
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).compactMap { match in
            guard !isMarkdownDestinationStart(match.range.location, in: nsSource) else { return nil }
            let email = nsSource.substring(with: match.range)
            return MarkdownSpan(
                kind: .link(destination: "mailto:" + email, title: nil),
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: 0),
                contentRange: match.range,
                closingMarkupRange: NSRange(location: match.range.location + match.range.length, length: 0)
            )
        }
    }

    private func parseURIAutolinks(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(#"<([A-Za-z][A-Za-z0-9+.-]{1,31}:[^<>\s]*)>"#) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).map { match in
            let contentRange = match.range(at: 1)
            let destination = nsSource.substring(with: contentRange)
            return autolinkSpan(match: match, contentRange: contentRange, destination: destination)
        }.filterUnescapedOpeningMarkup(in: nsSource, parser: self)
    }

    private func parseEmailAutolinks(_ source: String) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(
            #"<([A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})>"#,
            options: [.caseInsensitive]
        ) else { return [] }
        let nsSource = source as NSString
        let range = NSRange(location: 0, length: nsSource.length)
        return regex.matches(in: source, range: range).map { match in
            let contentRange = match.range(at: 1)
            let email = nsSource.substring(with: contentRange)
            return autolinkSpan(match: match, contentRange: contentRange, destination: "mailto:\(email)")
        }.filterUnescapedOpeningMarkup(in: nsSource, parser: self)
    }

    private func autolinkSpan(match: NSTextCheckingResult, contentRange: NSRange, destination: String) -> MarkdownSpan {
        MarkdownSpan(
            kind: .link(destination: destination, title: nil),
            sourceRange: match.range,
            openingMarkupRange: NSRange(location: match.range.location, length: 1),
            contentRange: contentRange,
            closingMarkupRange: NSRange(location: match.range.location + match.range.length - 1, length: 1)
        )
    }

    private func isMarkdownDestinationStart(_ location: Int, in source: NSString) -> Bool {
        guard location >= 2 else { return false }
        return source.substring(with: NSRange(location: location - 1, length: 1)) == "(" &&
            source.substring(with: NSRange(location: location - 2, length: 1)) == "]"
    }

    private func trimmedBareURLRange(_ range: NSRange, in source: NSString) -> NSRange {
        var length = range.length
        while length > 0 {
            let character = source.substring(with: NSRange(location: range.location + length - 1, length: 1))
            // GFM also trims trailing `*`, `_`, and `~`: adjacent to a bare URL
            // they are emphasis/strikethrough markers, not part of the link
            // (`*see https://example.com*`, `~~https://example.com~~`).
            if [".", ",", ";", ":", "!", "?", "*", "_", "~"].contains(character) {
                length -= 1
                continue
            }
            if character == ")", closingParenthesisIsTrailingPunctuation(in: range, length: length, source: source) {
                length -= 1
                continue
            }
            break
        }
        return NSRange(location: range.location, length: length)
    }

    private func closingParenthesisIsTrailingPunctuation(in range: NSRange, length: Int, source: NSString) -> Bool {
        var openCount = 0
        var closeCount = 0
        for offset in 0..<length {
            let character = source.substring(with: NSRange(location: range.location + offset, length: 1))
            if character == "(" { openCount += 1 }
            else if character == ")" { closeCount += 1 }
        }
        return closeCount > openCount
    }
}

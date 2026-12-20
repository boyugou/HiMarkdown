import Foundation

extension MarkdownParser {
    private static let dollarCharacterSet = CharacterSet(charactersIn: "$")

    /// Parses inline `$…$` math spans. Jumps straight to each `$` with a native
    /// character scan instead of testing every character in Swift — identical
    /// result, but a `$`-free (or `$`-sparse) document no longer pays a
    /// per-character walk.
    ///
    /// Currency guards keep prices out of math: an opening `$` immediately
    /// preceded by a digit, or a closing `$` immediately followed by one, is
    /// treated as text rather than a delimiter. The opening `$` may also not be
    /// followed by whitespace, nor the closing `$` preceded by it — which is
    /// what makes `the $5 and $x$` open math only at `$x$` (the candidate close
    /// after `$5` is preceded by a space).
    func parseInlineMath(_ source: String) -> [MarkdownSpan] {
        let nsSource = source as NSString
        var spans: [MarkdownSpan] = []
        var location = 0
        while location < nsSource.length {
            let nextDollar = nsSource.rangeOfCharacter(
                from: Self.dollarCharacterSet,
                options: [],
                range: NSRange(location: location, length: nsSource.length - location)
            )
            guard nextDollar.location != NSNotFound else { break }
            location = nextDollar.location
            guard !isEscaped(location: location, in: source) else {
                location += 1
                continue
            }
            let delimiterLength = nsSource.isASCIICharacter("$", at: location + 1) ? 2 : 1
            // The currency guard (a `$` hugged by a digit isn't math) applies only
            // to a single `$` — `$$` is never currency, so `5$$x$$` is real math.
            if delimiterLength == 1, location > 0 {
                let prev = nsSource.substring(with: NSRange(location: location - 1, length: 1))
                if prev.rangeOfCharacter(from: .decimalDigits) != nil {
                    location += 1
                    continue
                }
            }
            var closing = location + 1
            var found = false
            while closing < nsSource.length {
                if nsSource.isASCIICharacter("\n", at: closing) { break }
                if matchesInlineMathDelimiter(
                    at: closing,
                    delimiterLength: delimiterLength,
                    in: nsSource,
                    source: source
                ) {
                    found = true
                    break
                }
                closing += 1
            }
            guard found, closing > location + delimiterLength else {
                location += 1
                continue
            }
            // The closing `$` must not be preceded by whitespace, nor the
            // opening `$` followed by whitespace (mirrors the standard
            // Markdown-extra math rule). Without this,
            // `the $5 and $x$` mis-opens math at `$5`.
            let charAfterOpen = nsSource.substring(with: NSRange(location: location + delimiterLength, length: 1))
            let charBeforeClose = nsSource.substring(with: NSRange(location: closing - 1, length: 1))
            if charAfterOpen == " " || charAfterOpen == "\t" || charBeforeClose == " " || charBeforeClose == "\t" {
                location += 1
                continue
            }
            let afterClosing = closing + delimiterLength
            if delimiterLength == 1, afterClosing < nsSource.length {
                let next = nsSource.substring(with: NSRange(location: afterClosing, length: 1))
                if next.rangeOfCharacter(from: .decimalDigits) != nil {
                    location += 1
                    continue
                }
            }
            let contentRange = NSRange(
                location: location + delimiterLength,
                length: closing - location - delimiterLength
            )
            spans.append(
                MarkdownSpan(
                    kind: .inlineMath,
                    sourceRange: NSRange(location: location, length: afterClosing - location),
                    openingMarkupRange: NSRange(location: location, length: delimiterLength),
                    contentRange: contentRange,
                    closingMarkupRange: NSRange(location: closing, length: delimiterLength)
                )
            )
            location = afterClosing
        }
        return spans
    }

    private func matchesInlineMathDelimiter(
        at location: Int,
        delimiterLength: Int,
        in nsSource: NSString,
        source: String
    ) -> Bool {
        guard !isEscaped(location: location, in: source) else { return false }
        for offset in 0..<delimiterLength {
            guard nsSource.isASCIICharacter("$", at: location + offset) else { return false }
        }
        if delimiterLength == 1,
           location + 1 < nsSource.length,
           nsSource.isASCIICharacter("$", at: location + 1) {
            return false
        }
        return true
    }
}

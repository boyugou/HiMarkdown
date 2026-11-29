import Foundation

extension MarkdownParser {
    /// Parses LaTeX-style inline math delimiters `\(…\)` into `.inlineMath`
    /// spans. Opt-in via `syntaxOptions.latexMathDelimiters` because `\(` and
    /// `\[` overlap with the backslash-escape syntax for literal parens and
    /// brackets; users enabling LaTeX math accept the shift.
    ///
    /// The opener `\(` must be followed by non-whitespace content and the
    /// closer `\)` must close on the same paragraph (no blank line between).
    /// The content is the math source between the delimiters.
    func parseLaTeXInlineMath(_ source: String) -> [MarkdownSpan] {
        // Inline `\(…\)` first; `\[…\]` display-form is rendered as an inline
        // span too (the exporter's `.inlineMath` case wraps it as `\(…\)`,
        // which MathJax also accepts as display when written `\[…\]`). For
        // simple inline-only emission both forms become inline `\(…\)` in the
        // output; users who want true display block math should use `$$…$$`.
        parseLaTeXMathPairs(source, openerChar: 0x28, closerChar: 0x29)
            + parseLaTeXMathPairs(source, openerChar: 0x5B, closerChar: 0x5D)
    }

    private func parseLaTeXMathPairs(_ source: String, openerChar: unichar, closerChar: unichar) -> [MarkdownSpan] {
        let nsSource = source as NSString
        let total = nsSource.length
        var spans: [MarkdownSpan] = []
        var i = 0
        while i + 1 < total {
            let c = nsSource.character(at: i)
            let next = nsSource.character(at: i + 1)
            guard c == 0x5C, next == openerChar else {
                i += 1
                continue
            }
            // Skip if the backslash is itself escaped (`\\(` — literal `\(`).
            if isEscaped(location: i, in: source) {
                i += 2
                continue
            }
            // The opener must not be followed by whitespace and the content
            // must not be empty.
            guard i + 2 < total else { break }
            let afterOpener = nsSource.character(at: i + 2)
            if afterOpener == 0x20 || afterOpener == 0x09 || afterOpener == 0x0A || afterOpener == 0x0D {
                i += 2
                continue
            }
            // Scan for `\)` closer on the same line / paragraph.
            var j = i + 2
            var found = -1
            while j + 1 < total {
                let cj = nsSource.character(at: j)
                if cj == 0x0A || cj == 0x0D { break }   // newline ends the search
                // The closer backslash must not itself be escaped: in `\(x\\)`
                // the `\\` is a literal backslash, so the `)` is bare and the
                // span has no valid closer (rather than closing one char early).
                if cj == 0x5C, nsSource.character(at: j + 1) == closerChar,
                   !isEscaped(location: j, in: source) {
                    found = j
                    break
                }
                j += 1
            }
            guard found >= 0, found > i + 2 else {
                i += 2
                continue
            }
            // Closer must not be preceded by whitespace.
            let beforeCloser = nsSource.character(at: found - 1)
            if beforeCloser == 0x20 || beforeCloser == 0x09 || beforeCloser == 0x0A || beforeCloser == 0x0D {
                i += 2
                continue
            }
            let sourceRange = NSRange(location: i, length: found + 2 - i)
            let contentRange = NSRange(location: i + 2, length: found - (i + 2))
            spans.append(MarkdownSpan(
                kind: .inlineMath,
                sourceRange: sourceRange,
                openingMarkupRange: NSRange(location: i, length: 2),
                contentRange: contentRange,
                closingMarkupRange: NSRange(location: found, length: 2)
            ))
            i = found + 2
        }
        return spans
    }
}

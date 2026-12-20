import Foundation

extension MarkdownParser {
    func parseMathBlockDelimiter(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // A delimiter is a bare `$$` fence (open or close) or a complete
        // single-line `$$…$$`. A line that merely starts with `$$` but carries
        // other content (e.g. prose `$$ saved`) is NOT a fence — treating it as
        // one would open an unterminated block that swallows the rest of the
        // document.
        guard trimmed == "$$" || isSingleLineMathBlock(trimmed) else { return nil }
        return MarkdownBlock(
            kind: .mathBlockDelimiter,
            sourceRange: lineRange,
            markupRange: lineRange,
            contentRange: lineRange
        )
    }

    func isSingleLineMathBlock(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$"), trimmed.count >= 4 else { return false }
        let inner = trimmed.dropFirst(2).dropLast(2)
        return !inner.isEmpty
    }

    func makeMathBlock(
        opening: MarkdownBlock,
        closing: MarkdownBlock?,
        source: String,
        singleLine: Bool
    ) -> MarkdownBlock {
        let nsSource = source as NSString

        if singleLine {
            let line = nsSource.substring(with: opening.sourceRange) as NSString
            let trimStart = leadingWhitespaceLength(in: line as String)
            var trimEnd = line.length
            while trimEnd > trimStart {
                let character = line.substring(with: NSRange(location: trimEnd - 1, length: 1))
                if character == " " || character == "\t" {
                    trimEnd -= 1
                } else {
                    break
                }
            }
            let openingRange = NSRange(location: opening.sourceRange.location + trimStart, length: 2)
            let closingRange = NSRange(location: opening.sourceRange.location + trimEnd - 2, length: 2)
            let contentStart = openingRange.location + 2
            let contentEnd = closingRange.location
            return MarkdownBlock(
                kind: .mathBlock,
                sourceRange: opening.sourceRange,
                markupRange: openingRange,
                trailingMarkupRange: closingRange,
                contentRange: NSRange(location: contentStart, length: max(0, contentEnd - contentStart))
            )
        }

        let contentStart = opening.sourceRange.location + opening.sourceRange.length + lineBreakLength(
            after: opening.sourceRange,
            in: source
        )
        let closingStart = closing?.sourceRange.location ?? nsSource.length
        let contentEnd = max(contentStart, closingStart - lineBreakLength(before: closingStart, in: source))
        let blockEnd = if let closing {
            closing.sourceRange.location + closing.sourceRange.length
        } else {
            contentEnd
        }

        return MarkdownBlock(
            kind: .mathBlock,
            sourceRange: NSRange(
                location: opening.sourceRange.location,
                length: max(0, blockEnd - opening.sourceRange.location)
            ),
            markupRange: opening.sourceRange,
            trailingMarkupRange: closing?.sourceRange,
            contentRange: NSRange(location: contentStart, length: max(0, contentEnd - contentStart))
        )
    }

    private func leadingWhitespaceLength(in line: String) -> Int {
        var length = 0
        for character in line {
            if character == " " || character == "\t" {
                length += 1
            } else {
                break
            }
        }
        return length
    }
}

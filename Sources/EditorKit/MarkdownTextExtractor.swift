import Foundation
import MarkdownCore

/// Returns the reader-facing text of a Markdown source, with all
/// block- and span-level markup stripped. Code-block contents are
/// preserved verbatim.
public enum MarkdownTextExtractor {
    public static func plainContent(of source: String) -> String {
        guard !source.isEmpty else { return "" }

        var statistics = ParseStatistics()
        let state = MarkdownParser().resolveParse(
            source: source, prior: nil, pendingRange: nil, spliceAllowed: false, statistics: &statistics
        ).state
        let parsed = state.document
        let nsSource = source as NSString
        let totalLength = nsSource.length

        // Mark every UTF-16 unit as kept (true) or skipped (false).
        var keep = [Bool](repeating: true, count: totalLength)
        // Tracks units that should be replaced by a single newline.
        var newlineReplacement = [Bool](repeating: false, count: totalLength)
        // Tracks units that should be replaced by a single space.
        var spaceReplacement = [Bool](repeating: false, count: totalLength)

        func drop(_ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            let end = min(range.location + range.length, totalLength)
            if range.location < end {
                for i in range.location..<end { keep[i] = false }
            }
        }

        func dropEntireBlock(_ block: MarkdownBlock) {
            drop(block.sourceRange)
        }

        func dropMarkup(_ block: MarkdownBlock) {
            if let m = block.markupRange { drop(m) }
            if let t = block.trailingMarkupRange { drop(t) }
        }

        // Block-level handling.
        for block in parsed.blocks {
            switch block.kind {
            case .thematicBreak,
                 .frontMatter,
                 .htmlComment,
                 .referenceDefinition,
                 .footnoteDefinition,
                 .fencedCodeDelimiter,
                 .mathBlockDelimiter,
                 .tableSeparatorRow:
                dropEntireBlock(block)
            case .fencedCodeBlock, .indentedCodeBlock, .mathBlock:
                // Preserve content verbatim; strip delimiter markup if any.
                dropMarkup(block)
            case .tableHeaderRow, .tableDataRow:
                // Replace every `|` within the row with a space so cells
                // read as separated words.
                dropMarkup(block)
                let range = block.sourceRange
                let end = min(range.location + range.length, totalLength)
                if range.location < end {
                    for i in range.location..<end {
                        let unit = nsSource.character(at: i)
                        if unit == 0x7C /* | */ {
                            spaceReplacement[i] = true
                            keep[i] = false
                        }
                    }
                }
            case .blank:
                dropEntireBlock(block)
            default:
                dropMarkup(block)
            }
        }

        // Span-level handling: strip markup, replace whole-span for some kinds.
        for span in parsed.spans + state.nestedEmphasis + state.nestedLinks + state.linkedImages.map(\.image) {
            switch span.kind {
            case .strong, .emphasis, .strongEmphasis, .code, .strikethrough,
                 .highlight, .inlineMath, .subscriptText, .superscriptText,
                 .htmlUnderline, .htmlInlineTag, .ruby:
                // For ruby, dropping the markup keeps BASE (contentRange) and
                // discards the `<rt>READING</rt>` annotation — plain text counts
                // and statistics measure the visible base word.
                drop(span.openingMarkupRange)
                drop(span.closingMarkupRange)
            case .link, .image:
                // Keep contentRange (link text / image alt); drop everything
                // else in the span's sourceRange.
                let s = span.sourceRange
                let c = span.contentRange
                let sEnd = min(s.location + s.length, totalLength)
                let cStart = c.location
                let cEnd = c.location + c.length
                if s.location < sEnd {
                    for i in s.location..<sEnd {
                        if i < cStart || i >= cEnd {
                            keep[i] = false
                        }
                    }
                }
            case .escape:
                // Drop the backslash; keep the escaped character (contentRange).
                drop(span.openingMarkupRange)
            case .hardLineBreak:
                // Replace marker with a newline.
                let r = span.openingMarkupRange
                let end = min(r.location + r.length, totalLength)
                if r.location < end {
                    newlineReplacement[r.location] = true
                    for i in r.location..<end { keep[i] = false }
                }
            case .footnoteReference:
                drop(span.sourceRange)
            case .wikilink:
                // Keep the display text (contentRange — the alias for
                // `[[target|alias]]`, the target otherwise, whitespace already
                // trimmed); drop the `[[`…`]]` and any `target|` prefix.
                let s = span.sourceRange
                let c = span.contentRange
                let sEnd = min(s.location + s.length, totalLength)
                let cStart = c.location
                let cEnd = c.location + c.length
                if s.location < sEnd {
                    for i in s.location..<sEnd {
                        if i < cStart || i >= cEnd {
                            keep[i] = false
                        }
                    }
                }
            case .hashtag:
                drop(span.openingMarkupRange)
            case .emoji:
                // Keep the literal `:name:` text intact.
                break
            }
        }

        // Assemble output.
        var result = String.UnicodeScalarView()
        result.reserveCapacity(totalLength)
        var utf16Buffer = [UInt16]()
        utf16Buffer.reserveCapacity(totalLength)
        for i in 0..<totalLength {
            if keep[i] {
                utf16Buffer.append(nsSource.character(at: i))
            } else if newlineReplacement[i] {
                utf16Buffer.append(0x0A)
            } else if spaceReplacement[i] {
                utf16Buffer.append(0x20)
            }
        }
        _ = result
        return String(utf16CodeUnits: utf16Buffer, count: utf16Buffer.count)
    }
}

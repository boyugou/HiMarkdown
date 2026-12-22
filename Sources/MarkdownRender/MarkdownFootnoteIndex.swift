import Foundation
import MarkdownCore
import PlatformKit

/// Builds an index of footnote definitions in a parsed Markdown document so
/// that callers (notably the attribute renderer) can resolve a footnote
/// reference label to the corresponding definition body text.
public enum MarkdownFootnoteIndex {
    /// Maps every `.footnoteDefinition` block in `document` from its label
    /// (the text between `[^` and `]:` on the markup line) to the trimmed
    /// definition body extracted from the block's `contentRange`.
    ///
    /// If multiple definitions share the same label, the first occurrence
    /// wins. Definitions whose markup line cannot be parsed as `[^label]:`
    /// are skipped.
    public static func definitionsByLabel(in document: ParsedMarkdown) -> [String: String] {
        let nsSource = document.source as NSString
        var result: [String: String] = [:]

        for block in document.blocks {
            guard case .footnoteDefinition = block.kind,
                  let markupRange = block.markupRange,
                  markupRange.location != NSNotFound,
                  markupRange.length > 0,
                  markupRange.location + markupRange.length <= nsSource.length else {
                continue
            }

            let markup = nsSource.substring(with: markupRange)
            guard let label = extractLabel(from: markup), result[label] == nil else {
                continue
            }

            var body: String
            if block.contentRange.location != NSNotFound,
               block.contentRange.length > 0,
               block.contentRange.location + block.contentRange.length <= nsSource.length {
                let raw = nsSource.substring(with: block.contentRange)
                body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                body = ""
            }
            let continuation = indentedContinuationLines(after: block.sourceRange, in: nsSource)
            if !continuation.isEmpty {
                var lines: [String] = []
                if !body.isEmpty {
                    lines.append(body)
                }
                lines.append(contentsOf: continuation)
                body = lines.joined(separator: "\n")
            }

            result[label] = body
        }

        return result
    }

    /// The references that show a note whose text differs between two renders. The note can be
    /// anywhere in the document, so the edit that changed it does not touch them.
    public static func references(
        in spans: [MarkdownSpan], whoseNoteChangedFrom previous: [String: String], to current: [String: String]
    ) -> [NSRange] {
        guard previous != current else { return [] }
        return spans.compactMap { span in
            guard case let .footnoteReference(label) = span.kind, previous[label] != current[label] else { return nil }
            return span.sourceRange
        }
    }

    /// Footnote definitions can continue onto following indented lines. For
    /// hover previews, include those lines without the continuation indentation
    /// so the tooltip reads like note text rather than raw block syntax.
    private static func indentedContinuationLines(after range: NSRange, in source: NSString) -> [String] {
        var cursor = nextLineStart(after: NSMaxRange(range), in: source)
        var lines: [String] = []
        var pendingBlankLines = 0

        while cursor < source.length {
            let lineRange = source.lineRange(for: NSRange(location: cursor, length: 0))
            guard lineRange.length > 0 else { break }
            let line = source.substring(with: lineRange)
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pendingBlankLines += 1
                cursor = NSMaxRange(lineRange)
                continue
            }
            guard let body = MarkdownParser.footnoteContinuationBody(in: line) else {
                break
            }
            if pendingBlankLines > 0 {
                lines.append(contentsOf: Array(repeating: "", count: pendingBlankLines))
            }
            lines.append(body.trimmingCharacters(in: .whitespacesAndNewlines))
            pendingBlankLines = 0
            cursor = NSMaxRange(lineRange)
        }

        return lines
    }

    private static func nextLineStart(after location: Int, in source: NSString) -> Int {
        var cursor = max(0, min(location, source.length))
        guard cursor < source.length else { return cursor }
        let character = source.character(at: cursor)
        if character == 13 {
            cursor += 1
            if cursor < source.length, source.character(at: cursor) == 10 {
                cursor += 1
            }
        } else if character == 10 {
            cursor += 1
        }
        return cursor
    }

    /// Extracts the label from a footnote definition markup substring of the
    /// shape `[^label]:` (optionally preceded by spaces or tabs). Returns
    /// `nil` if the substring does not match that shape or the label is
    /// empty.
    private static func extractLabel(from markup: String) -> String? {
        var index = markup.startIndex
        while index < markup.endIndex, markup[index] == " " || markup[index] == "\t" {
            index = markup.index(after: index)
        }
        guard markup.distance(from: index, to: markup.endIndex) >= 4 else {
            return nil
        }
        let prefixEnd = markup.index(index, offsetBy: 2)
        guard markup[index..<prefixEnd] == "[^" else {
            return nil
        }

        var cursor = prefixEnd
        while cursor < markup.endIndex {
            if markup[cursor] == "]" {
                let next = markup.index(after: cursor)
                guard next < markup.endIndex, markup[next] == ":" else {
                    return nil
                }
                let label = String(markup[prefixEnd..<cursor])
                return label.isEmpty ? nil : label
            }
            cursor = markup.index(after: cursor)
        }
        return nil
    }
}

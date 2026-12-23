import Foundation
import MarkdownCore

/// What the page shows of the notes of a document beside their source: a reference has the text of
/// its note as a tooltip, and both have a number.
public struct MarkdownFootnotes: Equatable, Sendable {
    public static let none = MarkdownFootnotes()

    /// The text of each note by its label. The first definition of a label counts.
    public private(set) var texts: [String: String] = [:]
    public private(set) var numbers = MarkdownFootnoteNumbers()
    /// The labels that several notes have. Only the first of them has the number.
    private var repeated: Set<String> = []

    private init() {}

    public init(in document: ParsedMarkdown) {
        let source = document.source as NSString
        for block in document.blocks {
            guard let label = block.footnoteLabel(in: source) else { continue }
            guard texts[label] == nil else {
                repeated.insert(label)
                continue
            }
            let first = source.substring(with: block.contentRange).trimmingCharacters(in: .whitespacesAndNewlines)
            let continuation = Self.indentedContinuationLines(after: block.sourceRange, in: source)
            texts[label] = ((first.isEmpty ? [] : [first]) + continuation).joined(separator: "\n")
        }
        if !texts.isEmpty { numbers = MarkdownFootnoteNumbers(document) }
    }

    /// The references and notes that look different than with `previous`. The edit that changed
    /// them can be anywhere in the document.
    public func places(
        changedFrom previous: Self, blocks: [MarkdownBlock], spans: [MarkdownSpan], in source: NSString
    ) -> [NSRange] {
        // Another one of several notes can have become the first one, with the same number.
        let repeated = repeated.union(previous.repeated)
        guard self != previous || !repeated.isEmpty else { return [] }
        let references = spans.compactMap { span -> NSRange? in
            guard case .footnoteReference(let label) = span.kind,
                  texts[label] != previous.texts[label] || numbers[label] != previous.numbers[label] else { return nil }
            return span.sourceRange
        }
        guard numbers != previous.numbers || !repeated.isEmpty else { return references }
        return references + blocks.compactMap { block in
            guard let label = block.footnoteLabel(in: source),
                  repeated.contains(label) || numbers[label] != previous.numbers[label] else { return nil }
            return block.sourceRange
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
}

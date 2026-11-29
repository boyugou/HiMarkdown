import Foundation

/// Leading front-matter geometry, shared by every scanner that needs to
/// skip or read the block (outline, document-title heuristic, root-url
/// reader). One close rule: the document must BEGIN with `---` or `+++`;
/// a YAML block (`---`) closes on `---` or `...`, a TOML block (`+++`)
/// closes on `+++` only; an unterminated opener is not front matter —
/// matching the block parser.
public enum MarkdownFrontMatter {
    /// Offset just past the closing fence line, or 0 when the document does
    /// not open with a terminated front-matter block.
    public static func leadingBlockEnd(in source: NSString) -> Int {
        guard source.length > 0 else { return 0 }
        let firstLine = source.lineRange(for: NSRange(location: 0, length: 0))
        let opener = source.substring(with: firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard opener == "---" || opener == "+++" else { return 0 }
        var cursor = NSMaxRange(firstLine)
        var sawContent = false
        while cursor < source.length {
            let lineRange = source.lineRange(for: NSRange(location: cursor, length: 0))
            let line = source.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
            let next = NSMaxRange(lineRange)
            if closes(opener: opener, line: line) { return sawContent ? next : 0 }
            // A blank line disqualifies the candidate (and an empty block is
            // two thematic breaks): matches the block parser.
            if line.isEmpty { return 0 }
            sawContent = true
            if next <= cursor { break }
            cursor = next
        }
        return 0
    }

    public static func closes(opener: String, line: String) -> Bool {
        opener == "---" ? (line == "---" || line == "...") : (line == "+++")
    }
}

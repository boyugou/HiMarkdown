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

    /// Returns the first matching scalar with its UTF-16 range, excluding
    /// surrounding whitespace and matching quotes.
    public static func scalar(forKey key: String, in source: NSString) -> (value: String, range: NSRange)? {
        let end = leadingBlockEnd(in: source)
        guard end > 0 else { return nil }
        var cursor = NSMaxRange(source.lineRange(for: NSRange(location: 0, length: 0)))
        while cursor < end {
            let lineRange = source.lineRange(for: NSRange(location: cursor, length: 0))
            let line = source.substring(with: lineRange)
            cursor = NSMaxRange(lineRange)
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].trimmingCharacters(in: .whitespaces) == key else { continue }
            let body = line[line.index(after: colon)...]
            guard let start = body.firstIndex(where: { !$0.isWhitespace }),
                  let last = body.lastIndex(where: { !$0.isWhitespace }) else { return nil }
            var range = NSRange(start...last, in: line)
            if start != last, line[start] == line[last], line[start] == "\"" || line[start] == "'" {
                range.location += 1
                range.length -= 2
            }
            guard range.length > 0 else { return nil }
            range.location += lineRange.location
            return (source.substring(with: range), range)
        }
        return nil
    }

    public static func closes(opener: String, line: String) -> Bool {
        opener == "---" ? (line == "---" || line == "...") : (line == "+++")
    }
}

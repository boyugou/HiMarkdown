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

    /// The values of a key that may hold one value or a list, written as
    /// `[a, b]` or as lines that begin with a hyphen.
    public static func values(forKey key: String, in source: NSString) -> [String] {
        let end = leadingBlockEnd(in: source)
        guard end > 0 else { return [] }
        let lines = source.substring(to: end).components(separatedBy: .newlines)
        guard let line = lines.firstIndex(where: { line in
            line.firstIndex(of: ":").map { line[..<$0].trimmingCharacters(in: .whitespaces) == key } ?? false
        }), let colon = lines[line].firstIndex(of: ":") else { return [] }
        let value = lines[line][lines[line].index(after: colon)...].trimmingCharacters(in: .whitespaces)
        let items: [String] = if value.isEmpty {
            lines[(line + 1)...].map { $0.trimmingCharacters(in: .whitespaces) }
                .prefix { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
        } else if value.hasPrefix("["), value.hasSuffix("]") {
            listItems(value.dropFirst().dropLast())
        } else {
            [value]
        }
        return items.map(unquoted).filter { !$0.isEmpty }
    }

    /// Divides a list at its commas, except those inside quotes.
    private static func listItems(_ list: Substring) -> [String] {
        var items = [""]
        var quote: Character?
        for character in list {
            if character == quote {
                quote = nil
            } else if quote == nil, character == "\"" || character == "'",
                      items[items.count - 1].allSatisfy(\.isWhitespace) {
                quote = character
            } else if quote == nil, character == "," {
                items.append("")
                continue
            }
            items[items.count - 1].append(character)
        }
        return items
    }

    private static func unquoted(_ value: String) -> String {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard value.count > 1, let first = value.first, first == "\"" || first == "'", value.last == first
        else { return value }
        return String(value.dropFirst().dropLast())
    }

    public static func closes(opener: String, line: String) -> Bool {
        opener == "---" ? (line == "---" || line == "...") : (line == "+++")
    }
}

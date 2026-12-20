import Foundation

extension MarkdownParser {
    /// A footnote label cannot cross a bracket or a source line break.
    /// An incomplete marker therefore cannot absorb a following reference.
    static let footnoteMarkerPattern = #"\[\^([^\[\]\r\n]+)\]"#

    /// An unescaped footnote opener reserves its caret even before the user
    /// supplies the closing bracket. Mask those carets as whitespace in the
    /// superscript scan so they cannot open, close, or extend a superscript.
    /// The scan keeps the original UTF-16 offsets and never edits the document.
    func sourceReservingFootnoteCarets(_ source: String) -> String {
        let original = source as NSString
        var scan: NSMutableString?
        var start = 0
        while start + 1 < original.length {
            let opener = original.range(
                of: "[^",
                options: .literal,
                range: NSRange(location: start, length: original.length - start)
            )
            guard opener.location != NSNotFound else { break }
            if !isEscaped(location: opener.location, in: original) {
                if scan == nil { scan = NSMutableString(string: source) }
                scan?.replaceCharacters(in: NSRange(location: opener.location + 1, length: 1), with: " ")
            }
            start = NSMaxRange(opener)
        }
        return scan.map { $0 as String } ?? source
    }

    /// Remove one four-column continuation indent, preserving the Markdown
    /// within the note. A tab in the prefix advances to the fourth column.
    package static func footnoteContinuationBody(in line: String) -> Substring? {
        var body = line[...]
        for _ in 0..<4 {
            guard let indent = body.first, indent == " " || indent == "\t" else { return nil }
            body.removeFirst()
            if indent == "\t" { break }
        }
        return body
    }

    /// Classifies a `[^label]: …` line as a footnote definition block, with the
    /// `[^label]:` marker as the markup range and the remainder as content.
    func parseFootnoteDefinition(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let nsLine = line as NSString
        guard nsLine.length >= 5,
              nsLine.substring(with: NSRange(location: 0, length: 2)) == "[^",
              let regex = MarkdownRegexCache.regex(Self.footnoteMarkerPattern + ":"),
              let match = regex.firstMatch(
                  in: line,
                  options: .anchored,
                  range: NSRange(location: 0, length: nsLine.length)
              ) else {
            return nil
        }
        let markerLength = match.range.length
        return MarkdownBlock(
            kind: .footnoteDefinition,
            sourceRange: lineRange,
            markupRange: NSRange(location: lineRange.location, length: markerLength),
            contentRange: NSRange(
                location: lineRange.location + markerLength,
                length: lineRange.length - markerLength
            )
        )
    }
}

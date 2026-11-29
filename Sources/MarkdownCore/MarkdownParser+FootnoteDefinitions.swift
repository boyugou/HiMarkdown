import Foundation

extension MarkdownParser {
    /// Classifies a `[^label]: …` line as a footnote definition block, with the
    /// `[^label]:` marker as the markup range and the remainder as content.
    /// Returns nil when the line is not a footnote definition.
    func parseFootnoteDefinition(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let nsLine = line as NSString
        guard nsLine.length >= 5,
              nsLine.substring(with: NSRange(location: 0, length: 2)) == "[^" else {
            return nil
        }
        guard let colonIndex = findFootnoteDefinitionMarker(in: nsLine) else { return nil }
        // `colonIndex` is the 0-based index of the `:`, so the marker `[^label]:`
        // spans `colonIndex + 1` characters. Anything beyond that is content.
        let markupLength = colonIndex + 1
        let contentStart = min(markupLength, nsLine.length)
        return MarkdownBlock(
            kind: .footnoteDefinition,
            sourceRange: lineRange,
            markupRange: NSRange(location: lineRange.location, length: contentStart),
            contentRange: NSRange(
                location: lineRange.location + contentStart,
                length: max(0, lineRange.length - contentStart)
            )
        )
    }

    /// Returns the index of the `:` that closes a `[^label]:` marker, or nil if
    /// the line does not contain a well-formed footnote-definition marker.
    private func findFootnoteDefinitionMarker(in nsLine: NSString) -> Int? {
        var i = 2
        while i < nsLine.length {
            let ch = nsLine.substring(with: NSRange(location: i, length: 1))
            if ch == "]" {
                // Reject an empty label (`[^]:`): the footnote index drops empty
                // labels, so such a line would be styled as a definition yet never
                // be navigable. Fall through to a plain paragraph instead, as the
                // reference-definition parser does for an empty label.
                guard i > 2,
                      i + 1 < nsLine.length,
                      nsLine.substring(with: NSRange(location: i + 1, length: 1)) == ":" else {
                    return nil
                }
                return i + 1
            }
            if ch == "\n" || ch == "\r" { return nil }
            i += 1
        }
        return nil
    }
}

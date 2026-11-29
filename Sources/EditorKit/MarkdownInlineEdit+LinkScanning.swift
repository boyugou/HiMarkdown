import Foundation
import MarkdownCore

public extension MarkdownInlineEditor {
    static func closingBracketLocation(from location: Int, in source: NSString, text: String) -> Int? {
        matchingCloseLocation(open: 0x5B /* [ */, close: 0x5D /* ] */, from: location, in: source, text: text)
    }

    static func closingParenthesisLocation(from location: Int, in source: NSString, text: String) -> Int? {
        matchingCloseLocation(open: 0x28 /* ( */, close: 0x29 /* ) */, from: location, in: source, text: text)
    }

    /// Scans forward for the unescaped `close` delimiter that balances nested
    /// `open`/`close` pairs, stopping at a line break. Compares raw UTF-16 units
    /// (`character(at:)`) rather than allocating a one-character String per
    /// position — the scan can cross a link/image destination that is a large
    /// inline base64 data URL on an interactive link command.
    private static func matchingCloseLocation(
        open: unichar, close: unichar, from location: Int, in source: NSString, text: String
    ) -> Int? {
        var depth = 0
        var cursor = location
        while cursor < source.length {
            let unit = source.character(at: cursor)
            if unit == 0x0A || unit == 0x0D { return nil }
            if unit == open, !MarkdownInlineEscaping.isEscaped(location: cursor, in: text) {
                depth += 1
            } else if unit == close, !MarkdownInlineEscaping.isEscaped(location: cursor, in: text) {
                if depth == 0 { return cursor }
                depth -= 1
            }
            cursor += 1
        }
        return nil
    }
}

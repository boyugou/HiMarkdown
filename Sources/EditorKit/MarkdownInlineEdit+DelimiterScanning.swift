import Foundation
import MarkdownCore

/// Low-level delimiter predicates shared by the inline-emphasis removal logic:
/// recognizing the delimiter's marker character, whether it flanks on
/// whitespace (everything but inline code), and whether a delimiter run stands
/// alone rather than abutting another of the same marker (which would make it
/// part of a longer delimiter, e.g. `**` when scanning for `*`).
public extension MarkdownInlineEditor {
    static func delimiterCharacter(_ delimiter: String) -> String {
        String(delimiter.prefix(1))
    }

    static func delimiterFlanks(_ delimiter: String) -> Bool {
        delimiter != "`"
    }

    static func isWhitespaceCharacter(_ source: NSString, at index: Int) -> Bool {
        guard index >= 0, index < source.length else { return false }
        let c = source.character(at: index)
        return c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D
    }

    static func isStandaloneDelimiter(in source: NSString, range: NSRange, delimiter: String) -> Bool {
        let marker = delimiterCharacter(delimiter)
        let previousLocation = range.location - 1
        if previousLocation >= 0,
           source.substring(with: NSRange(location: previousLocation, length: 1)) == marker {
            return false
        }

        let nextLocation = range.location + range.length
        if nextLocation < source.length,
           source.substring(with: NSRange(location: nextLocation, length: 1)) == marker {
            return false
        }

        return true
    }
}

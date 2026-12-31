import Foundation
import MarkdownCore

public enum MarkdownLineEndingInference {
    public static func lineEnding(
        in source: NSString,
        startingAt start: Int,
        before end: Int
    ) -> String? {
        var index = max(0, start)
        let upperBound = min(end, source.length)

        while index < upperBound {
            let character = source.character(at: index)
            if character == 13 {
                let nextIndex = index + 1
                if nextIndex < source.length, source.character(at: nextIndex) == 10 {
                    return "\r\n"
                }
                return "\r"
            }

            if character == 10 {
                return "\n"
            }

            index += 1
        }

        return nil
    }

    public static func lineEndingBeforeInsertion(in source: NSString, insertionLocation: Int) -> String? {
        guard insertionLocation > 0 else {
            return nil
        }

        var index = min(insertionLocation, source.length) - 1
        while index >= 0 {
            let character = source.character(at: index)
            if character == 10 {
                let previousIndex = index - 1
                return previousIndex >= 0 && source.character(at: previousIndex) == 13 ? "\r\n" : "\n"
            }

            if character == 13 {
                return "\r"
            }

            index -= 1
        }

        return nil
    }

    public static func inferredNewline(
        in source: NSString,
        lineRange: NSRange,
        insertionLocation: Int
    ) -> String {
        if let lineEnding = lineEnding(
            in: source,
            startingAt: lineRange.location,
            before: lineRange.upperBound
        ) {
            return lineEnding
        }

        if let precedingLineEnding = lineEndingBeforeInsertion(
            in: source,
            insertionLocation: insertionLocation
        ) {
            return precedingLineEnding
        }

        return "\n"
    }

    /// Keep the inserted break distinct from both authored neighbors.
    static func separatedNewline(_ newline: String, in source: NSString, replacing range: NSRange) -> String {
        let joinsPrevious = newline == "\n" && range.location > 0 && source.character(at: range.location - 1) == 0x0D
        let joinsFollowing = newline == "\r" && NSMaxRange(range) < source.length && source
            .character(at: NSMaxRange(range)) == 0x0A
        return joinsPrevious || joinsFollowing ? "\r\n" : newline
    }

    /// The break at this exact line boundary, including the separators
    /// TextKit recognizes in pasted text. Unlike newline inference this
    /// never borrows an earlier line's ending.
    static func lineBreak(before location: Int, in source: NSString) -> String? {
        guard location > 0, location <= source.length else { return nil }
        switch source.character(at: location - 1) {
        case 0x0A:
            return location >= 2 && source.character(at: location - 2) == 0x0D ? "\r\n" : "\n"
        case 0x0D: return "\r"
        case 0x85: return "\u{85}"
        case 0x2028: return "\u{2028}"
        case 0x2029: return "\u{2029}"
        default: return nil
        }
    }

    public static func hasTrailingLineEnding(_ text: String) -> Bool {
        let source = text as NSString
        return lineBreak(before: source.length, in: source) != nil
    }

    public static func removingTrailingLineEnding(from text: String) -> String {
        let source = text as NSString
        guard let ending = lineBreak(before: source.length, in: source) else { return text }
        return source.substring(to: source.length - ending.utf16.count)
    }
}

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

    public static func hasTrailingLineEnding(_ text: String) -> Bool {
        let source = text as NSString
        guard source.length > 0 else {
            return false
        }

        let last = source.character(at: source.length - 1)
        return last == 10 || last == 13
    }

    public static func removingTrailingLineEnding(from text: String) -> String {
        let source = text as NSString
        guard source.length > 0 else {
            return text
        }

        let last = source.character(at: source.length - 1)
        if last == 10 {
            let previousIndex = source.length - 2
            let dropLength = previousIndex >= 0 && source.character(at: previousIndex) == 13 ? 2 : 1
            return source.substring(to: source.length - dropLength)
        }

        if last == 13 {
            return source.substring(to: source.length - 1)
        }

        return text
    }
}

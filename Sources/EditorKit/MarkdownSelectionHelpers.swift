import Foundation
import MarkdownCore

public enum MarkdownSelectionHelpers {
    /// Returns the range of the line containing `location`, excluding any
    /// trailing newline characters (`\n`, `\r`, or `\r\n`). When `location`
    /// is at the end of input, returns the range of the last line. For an
    /// empty string, returns a zero-length range at the origin.
    public static func lineRangeExcludingNewline(in text: String, at location: Int) -> NSRange {
        let source = text as NSString
        let length = source.length
        let clamped = max(0, min(location, length))
        let lineRange = source.lineRange(for: NSRange(location: clamped, length: 0))
        let trimmedLength = lengthByTrimmingTrailingNewline(from: lineRange, in: source)
        return NSRange(location: lineRange.location, length: trimmedLength)
    }

    /// Returns the Markdown paragraph containing `location`, excluding trailing
    /// line endings. Unlike `NSString.paragraphRange`, this treats soft-wrapped
    /// non-empty lines as one paragraph and stops at blank lines.
    public static func paragraphRangeExcludingNewline(in text: String, at location: Int) -> NSRange {
        let source = text as NSString
        let length = source.length
        guard length > 0 else {
            return NSRange(location: 0, length: 0)
        }

        let clamped = max(0, min(location, length))
        let lineRange = source.lineRange(for: NSRange(location: clamped, length: 0))
        guard !isBlankLine(lineRange, in: source) else {
            let trimmedLength = lengthByTrimmingTrailingNewline(from: lineRange, in: source)
            return NSRange(location: lineRange.location, length: trimmedLength)
        }

        var paragraphStart = lineRange.location
        var paragraphEnd = lineRange.location + lengthByTrimmingTrailingNewline(from: lineRange, in: source)

        var previousProbe = paragraphStart
        while previousProbe > 0 {
            let previousLine = source.lineRange(for: NSRange(location: previousProbe - 1, length: 0))
            guard !isBlankLine(previousLine, in: source) else {
                break
            }
            paragraphStart = previousLine.location
            previousProbe = paragraphStart
        }

        var nextProbe = NSMaxRange(lineRange)
        while nextProbe < length {
            let nextLine = source.lineRange(for: NSRange(location: nextProbe, length: 0))
            guard !isBlankLine(nextLine, in: source) else {
                break
            }
            paragraphEnd = nextLine.location + lengthByTrimmingTrailingNewline(from: nextLine, in: source)

            let nextEnd = NSMaxRange(nextLine)
            guard nextEnd > nextProbe else {
                break
            }
            nextProbe = nextEnd
        }

        return NSRange(location: paragraphStart, length: paragraphEnd - paragraphStart)
    }

    private static func lengthByTrimmingTrailingNewline(from range: NSRange, in source: NSString) -> Int {
        var trimmedLength = range.length
        if trimmedLength > 0 {
            let lastIndex = range.location + trimmedLength - 1
            let lastChar = source.substring(with: NSRange(location: lastIndex, length: 1))
            if lastChar == "\n" || lastChar == "\r" {
                trimmedLength -= 1
                if trimmedLength > 0 {
                    let preLastIndex = range.location + trimmedLength - 1
                    let preLast = source.substring(with: NSRange(location: preLastIndex, length: 1))
                    if lastChar == "\n" && preLast == "\r" {
                        trimmedLength -= 1
                    }
                }
            }
        }
        return trimmedLength
    }

    private static func isBlankLine(_ range: NSRange, in source: NSString) -> Bool {
        let trimmedLength = lengthByTrimmingTrailingNewline(from: range, in: source)
        guard trimmedLength > 0 else {
            return true
        }

        let content = source.substring(with: NSRange(location: range.location, length: trimmedLength))
        return content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

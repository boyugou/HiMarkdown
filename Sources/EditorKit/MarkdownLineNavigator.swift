import Foundation
import MarkdownCore

public enum MarkdownLineNavigator {
    public static func oneBasedLineNumber(containing characterLocation: Int, in text: String) -> Int {
        let source = text as NSString
        guard source.length > 0 else {
            return 1
        }

        let clampedLocation = max(0, min(characterLocation, source.length))
        var currentLine = 1
        var location = 0

        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            if NSLocationInRange(clampedLocation, lineRange) || clampedLocation == lineRange.location {
                return currentLine
            }

            let next = NSMaxRange(lineRange)
            if next <= location {
                break
            }
            location = next
            currentLine += 1
        }

        if clampedLocation == source.length, endsWithLineEnding(source) {
            return currentLine
        }

        return max(1, currentLine - 1)
    }

    public static func range(forOneBasedLine lineNumber: Int, in text: String) -> NSRange? {
        guard lineNumber > 0 else {
            return nil
        }

        let source = text as NSString
        guard source.length > 0 else {
            return NSRange(location: 0, length: 0)
        }

        var currentLine = 1
        var location = 0
        var lastLineRange = NSRange(location: 0, length: 0)

        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let contentRange = lineContentRange(in: source, lineRange: lineRange)
            lastLineRange = contentRange

            if currentLine == lineNumber {
                return contentRange
            }

            let next = NSMaxRange(lineRange)
            if next <= location {
                break
            }
            location = next
            currentLine += 1
        }

        if location == source.length,
           endsWithLineEnding(source),
           currentLine == lineNumber {
            return NSRange(location: source.length, length: 0)
        }

        if location == source.length, endsWithLineEnding(source) {
            return NSRange(location: source.length, length: 0)
        }

        return lastLineRange
    }

    private static func lineContentRange(in source: NSString, lineRange: NSRange) -> NSRange {
        var length = lineRange.length
        while length > 0 {
            let character = source.character(at: lineRange.location + length - 1)
            if character == 10 || character == 13 {
                length -= 1
            } else {
                break
            }
        }
        return NSRange(location: lineRange.location, length: length)
    }

    private static func endsWithLineEnding(_ source: NSString) -> Bool {
        guard source.length > 0 else {
            return false
        }

        let character = source.character(at: source.length - 1)
        return character == 10 || character == 13
    }
}

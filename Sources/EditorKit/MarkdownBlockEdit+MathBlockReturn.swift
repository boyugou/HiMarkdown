import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func mathBlockExitEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        guard currentLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              selectedRange.location <= NSMaxRange(lineRange),
              isInsideOpenMathBlock(source: source, before: lineRange.location) else {
            return nil
        }

        let nextLineLocation = NSMaxRange(lineRange)
        guard let closingLineRange = nextNonBlankMathLineRange(in: source, startingAt: nextLineLocation) else {
            return unclosedMathExitEdit(source: source, selectedRange: selectedRange, lineRange: lineRange)
        }

        let closingContentRange = lineContentRange(in: source, lineRange: closingLineRange)
        let closingLine = source.substring(with: closingContentRange)
        guard isMathDelimiterLine(closingLine) else {
            return nil
        }

        let closingLineEnd = NSMaxRange(closingContentRange)
        let nextInsertionLocation = NSMaxRange(closingLineRange)
        if nextInsertionLocation > closingLineEnd {
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: nextInsertionLocation, length: 0),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: nextInsertionLocation, length: 0)
            )
        }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: closingLineEnd, length: 0),
            replacementString: newline,
            selectedRangeAfterEdit: NSRange(location: closingLineEnd + (newline as NSString).length, length: 0)
        )
    }

    static func mathBlockContentReturnEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        let indentation = leadingMathWhitespace(in: currentLine)
        guard !indentation.isEmpty else {
            return nil
        }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        let replacement = newline + indentation
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: selectedRange.location + (replacement as NSString).length, length: 0)
        )
    }

    /// True when `limit` sits inside a multi-line display-math block opened by
    /// a standalone `$$` delimiter. Fenced code is skipped so literal math
    /// examples inside code blocks do not affect Return behavior.
    static func isInsideOpenMathBlock(source: NSString, before limit: Int) -> Bool {
        unmatchedMathDelimiter(source: source, before: limit)
    }

    private static func unclosedMathExitEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange
    ) -> MarkdownBlockEdit {
        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        let insertionLocation = NSMaxRange(lineRange)
        let replacement = "$$" + newline
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: insertionLocation, length: 0),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: insertionLocation + (replacement as NSString).length, length: 0)
        )
    }

    private static func nextNonBlankMathLineRange(in source: NSString, startingAt start: Int) -> NSRange? {
        var location = start
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let contentRange = lineContentRange(in: source, lineRange: lineRange)
            let line = source.substring(with: contentRange)
            if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return lineRange
            }

            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }

        return nil
    }

    private static func unmatchedMathDelimiter(source: NSString, before limit: Int) -> Bool {
        var location = 0
        var hasOpenMath = false
        var openFence: MarkdownFenceMarker?

        while location < limit {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            // Allocation-free peek: only lines that can begin a fence or a
            // `$$` delimiter are substring-ed and parsed.
            if MarkdownFenceMarkerParser.lineStartsWithCandidate(
                in: source, lineRange: lineRange, candidates: { (char: unichar) -> Bool in char == 0x60 || char == 0x7E || char == 0x24 }
            ) {
                let line = source.substring(with: lineContentRange(in: source, lineRange: lineRange))

                if let fence = MarkdownFenceMarkerParser.marker(in: line) {
                    if openFence == nil {
                        openFence = fence
                    } else if fence.closes(openFence) {
                        openFence = nil
                    }
                } else if openFence == nil, isMathDelimiterLine(line) {
                    hasOpenMath.toggle()
                }
            }

            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }

        return hasOpenMath
    }

    private static func isMathDelimiterLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == "$$"
    }

    private static func leadingMathWhitespace(in line: String) -> String {
        let prefix = line.prefix { character in
            character == " " || character == "\t"
        }
        return String(prefix)
    }
}

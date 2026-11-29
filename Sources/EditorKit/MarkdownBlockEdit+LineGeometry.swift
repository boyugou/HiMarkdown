import Foundation
import MarkdownCore

// Line-geometry helpers shared by every block-edit calculator: trailing-
// ending trimming, selection-to-line expansion, and ending-preserving line
// splitting. Hosted apart from the dispatch file so its size budget stays
// for edit logic.
public extension MarkdownBlockEditor {
    static func lineContentRange(in source: NSString, lineRange: NSRange) -> NSRange {
        var length = lineRange.length
        while length > 0 {
            let character = source.substring(with: NSRange(location: lineRange.location + length - 1, length: 1))
            if character == "\n" || character == "\r" {
                length -= 1
            } else {
                break
            }
        }

        return NSRange(location: lineRange.location, length: length)
    }

    static func affectedLineRange(in source: NSString, selectedRange: NSRange) -> NSRange {
        let startLine = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let selectedEnd = selectedRange.location + selectedRange.length
        let endLocation = selectedRange.length > 0 ? max(selectedRange.location, selectedEnd - 1) : selectedEnd
        let endLine = source.lineRange(for: NSRange(location: min(endLocation, source.length), length: 0))
        return NSUnionRange(startLine, endLine)
    }

    static func splitLinesPreservingEndings(_ text: String) -> [String] {
        let source = text as NSString
        guard source.length > 0 else {
            return []
        }

        var lines: [String] = []
        var lineStart = 0
        var index = 0

        while index < source.length {
            let character = source.substring(with: NSRange(location: index, length: 1))
            if character == "\r" {
                let nextIndex = index + 1
                let lineEnd = nextIndex < source.length
                    && source.substring(with: NSRange(location: nextIndex, length: 1)) == "\n"
                    ? nextIndex + 1
                    : nextIndex
                lines.append(source.substring(with: NSRange(location: lineStart, length: lineEnd - lineStart)))
                lineStart = lineEnd
                index = lineEnd
                continue
            }

            if character == "\n" {
                let lineEnd = index + 1
                lines.append(source.substring(with: NSRange(location: lineStart, length: lineEnd - lineStart)))
                lineStart = lineEnd
                index = lineEnd
                continue
            }

            index += 1
        }

        if lineStart < source.length {
            lines.append(source.substring(with: NSRange(location: lineStart, length: source.length - lineStart)))
        }

        return lines
    }
}

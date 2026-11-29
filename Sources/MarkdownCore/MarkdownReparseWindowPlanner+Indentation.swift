import Foundation

extension MarkdownReparseWindowPlanner {
    /// A line indented four or more columns takes its block kind from the line
    /// above it (code unless that line holds paragraph text), so a reparse
    /// window must contain the line above an indented first line and every
    /// indented line directly below its last line. Otherwise the slice parse
    /// classifies those lines without the neighbor that decides them.
    func closedOverIndentedDependents(_ window: NSRange, in source: NSString) -> NSRange {
        var start = window.location
        var end = NSMaxRange(window)
        while start > 0, isIndentedCodeCandidate(in: source, lineStart: start) {
            start = source.lineRange(for: NSRange(location: start - 1, length: 0)).location
        }
        while end < source.length, isIndentedCodeCandidate(in: source, lineStart: end) {
            end = NSMaxRange(source.lineRange(for: NSRange(location: end, length: 0)))
        }
        return NSRange(location: start, length: end - start)
    }

    /// Mirrors the parser's indented-code test: a leading tab, or four leading
    /// space/tab characters, on a line that is not blank.
    private func isIndentedCodeCandidate(in source: NSString, lineStart: Int) -> Bool {
        let lineEnd = NSMaxRange(source.lineRange(for: NSRange(location: lineStart, length: 0)))
        var indent = 0
        var sawContent = false
        var index = lineStart
        while index < lineEnd {
            let unit = source.character(at: index)
            if unit == 0x20 || unit == 0x09 || unit == 0xFEFF {
                indent += 1
            } else if unit != 0x0A && unit != 0x0D {
                sawContent = true
                break
            }
            index += 1
        }
        guard sawContent else { return false }
        return source.character(at: lineStart) == 0x09 || indent >= 4
    }
}

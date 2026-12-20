import Foundation

public struct SourceLineIndex: Equatable {
    public struct Line: Equatable {
        public let contentRange: NSRange
        public let fullRange: NSRange

        public init(contentRange: NSRange, fullRange: NSRange) {
            self.contentRange = contentRange
            self.fullRange = fullRange
        }
    }

    public let lines: [Line]

    public init(_ source: String) {
        let nsSource = source as NSString
        let length = nsSource.length
        var builtLines: [Line] = []

        if length > 0 {
            // Copy the UTF-16 units once and scan the buffer. The previous
            // per-position `substring(with:)` allocated a String per character —
            // ~1 M allocations on a 1 MB document, and this index is rebuilt on
            // every keystroke by the incremental-reparse planner.
            var buffer = [unichar](repeating: 0, count: length)
            nsSource.getCharacters(&buffer, range: NSRange(location: 0, length: length))

            var location = 0
            while location < length {
                let lineStart = location
                var contentEnd = location
                while contentEnd < length {
                    let unit = buffer[contentEnd]
                    if unit == 0x0A || unit == 0x0D { break } // \n or \r
                    contentEnd += 1
                }

                var fullEnd = contentEnd
                if fullEnd < length {
                    if buffer[fullEnd] == 0x0D, fullEnd + 1 < length {
                        fullEnd += buffer[fullEnd + 1] == 0x0A ? 2 : 1
                    } else {
                        fullEnd += 1
                    }
                }

                builtLines.append(
                    Line(
                        contentRange: NSRange(location: lineStart, length: contentEnd - lineStart),
                        fullRange: NSRange(location: lineStart, length: fullEnd - lineStart)
                    )
                )
                location = fullEnd
            }
        }

        if source.isEmpty {
            builtLines.append(Line(
                contentRange: NSRange(location: 0, length: 0),
                fullRange: NSRange(location: 0, length: 0)
            ))
        }

        lines = builtLines
    }

    /// `affectedFullLineRange` without building the line table: O(edited
    /// lines) `NSString.lineRange` queries instead of an O(document) UTF-16
    /// copy and scan. The reparse planner calls this on EVERY keystroke, where
    /// the full index rebuild was the dominant documented per-keystroke cost;
    /// behavior is pinned equal to the instance method by a sweep test.
    ///
    /// A zero-length caret at a line boundary widens to BOTH adjacent lines
    /// (it touches the previous line's upper bound and the next line's start),
    /// matching the index form's filter.
    public static func affectedFullLineRange(for editRange: NSRange, in source: NSString) -> NSRange? {
        let length = source.length
        guard length > 0 else { return nil }
        guard editRange.location >= 0, editRange.location + editRange.length <= length else { return nil }

        if editRange.length == 0 {
            let caret = editRange.location
            let start = caret > 0
                ? source.lineRange(for: NSRange(location: caret - 1, length: 0)).location
                : 0
            let end = caret < length
                ? NSMaxRange(source.lineRange(for: NSRange(location: caret, length: 0)))
                : length
            return NSRange(location: start, length: end - start)
        }

        // Lines strictly intersecting the edit: a line ending exactly at the
        // edit's start (or starting at its end) is untouched.
        let start = source.lineRange(for: NSRange(location: editRange.location, length: 0)).location
        let end = NSMaxRange(source.lineRange(for: NSRange(
            location: editRange.location + editRange.length - 1,
            length: 0
        )))
        return NSRange(location: start, length: end - start)
    }

    public func affectedFullLineRange(for editRange: NSRange) -> NSRange? {
        guard !lines.isEmpty else {
            return nil
        }

        let editUpperBound = editRange.length == 0 ? editRange.location : editRange.location + editRange.length
        let touchedLines = lines.filter { line in
            if editRange.length == 0 {
                return NSLocationInRange(editRange.location, line.fullRange) || editRange.location == line.fullRange
                    .upperBound
            }

            return line.fullRange.location < editUpperBound && line.fullRange.upperBound > editRange.location
        }

        guard let first = touchedLines.first, let last = touchedLines.last else {
            return nil
        }

        return NSRange(location: first.fullRange.location, length: last.fullRange.upperBound - first.fullRange.location)
    }
}

private extension NSRange {
    var upperBound: Int {
        location + length
    }
}

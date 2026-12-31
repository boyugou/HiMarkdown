import Foundation

/// Cell boundaries in one physical pipe row, in TextKit's UTF-16 coordinates.
/// Ranges include the cell's padding and exclude delimiters and the line ending.
public struct MarkdownTableRow {
    private let source: NSString
    public let cellRanges: [NSRange]
    public let contentEnd: Int
    public let delimiterCount: Int

    public init(_ line: String) {
        let source = line as NSString
        self.source = source
        var start = 0
        var end = 0
        var escaped = false
        var ranges: [NSRange] = []
        for unit in line.utf16 {
            if unit == 10 || unit == 13 || unit == 0x2028 || unit == 0x2029 { break }
            if unit == 0x7C, !escaped {
                ranges.append(NSRange(location: start, length: end - start))
                start = end + 1
            }
            escaped = unit == 0x5C && !escaped
            end += 1
        }
        contentEnd = end
        delimiterCount = ranges.count
        ranges.append(NSRange(location: start, length: end - start))
        // An empty interior segment is a real cell. Only outer padding is
        // discarded, so both "a | b" and "| a | b |" have two columns.
        if let last = ranges.last, Self.trim(last, in: source).length == 0 { ranges.removeLast() }
        if let first = ranges.first, Self.trim(first, in: source).length == 0 { ranges.removeFirst() }
        cellRanges = ranges
    }

    public var cells: [String] {
        cellRanges.map { source.substring(with: Self.trim($0, in: source)) }
    }

    /// Resolves a cell's `\|` / `\\` escapes to the literal characters the grid
    /// and in-place editor present, leaving other backslashes intact.
    public static func displayText(forSourceCell cell: String) -> String {
        guard cell.utf8.contains(UInt8(ascii: "\\")) else { return cell }
        var result = ""
        result.reserveCapacity(cell.utf8.count)
        var escaped = false
        for character in cell.unicodeScalars {
            if escaped {
                if !character.isASCII || !isCellEscapeTarget(UInt16(character.value)) {
                    result.append("\\")
                }
                result.unicodeScalars.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.unicodeScalars.append(character)
            }
        }
        if escaped {
            result.append("\\")
        }
        return result
    }

    /// The source insertion boundary for a position after decoding cell escapes.
    package static func sourceOffset(forDisplayOffset offset: Int, in cell: String) -> Int {
        let source = cell as NSString
        var index = 0
        var remaining = max(0, offset)
        while remaining > 0, index < source.length {
            if source.character(at: index) == 0x5C, index + 1 < source.length,
               isCellEscapeTarget(source.character(at: index + 1)) {
                index += 1
            }
            index += 1
            remaining -= 1
        }
        return index
    }

    /// A caret between the two units of a cell escape has no exact
    /// counterpart in the field. Keep that caret in the source.
    package static func displayOffset(forSourceOffset offset: Int, in cell: String) -> Int? {
        let source = cell as NSString
        guard (0...source.length).contains(offset) else { return nil }
        var index = 0
        var result = offset
        while index < offset {
            if source.character(at: index) == 0x5C, index + 1 < source.length,
               isCellEscapeTarget(source.character(at: index + 1)) {
                index += 1
                guard index < offset else { return nil }
                result -= 1
            }
            index += 1
        }
        return result
    }

    private static func isCellEscapeTarget(_ unit: UInt16) -> Bool {
        unit == 0x5C || unit == 0x7C
    }

    public func contentRange(column: Int) -> NSRange? {
        guard cellRanges.indices.contains(column) else { return nil }
        return Self.trim(cellRanges[column], in: source)
    }

    public func column(at offset: Int) -> Int {
        cellRanges.firstIndex { offset <= NSMaxRange($0) } ?? max(0, cellRanges.count - 1)
    }

    private static func trim(_ range: NSRange, in source: NSString) -> NSRange {
        // Unit by unit: the backward search of Foundation misses the character
        // before half of a surrogate pair, and the forward search finds it.
        var start = range.location
        var end = NSMaxRange(range)
        while start < end, isPadding(source.character(at: start)) { start += 1 }
        guard start < end else {
            // In an empty padded cell the native caret follows the first space.
            return NSRange(location: range.location + min(1, range.length), length: 0)
        }
        while isPadding(source.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func isPadding(_ unit: unichar) -> Bool {
        if unit < 0x80 { return unit == 0x20 || unit == 0x09 }
        return UnicodeScalar(unit).map(CharacterSet.whitespaces.contains) ?? false
    }
}

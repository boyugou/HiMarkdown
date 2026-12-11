import Foundation

/// A checkbox inside a bullet or numbered list item. The list marker still
/// owns the item's numbering and indentation; checkbox ranges address source.
public struct MarkdownTaskListMarker {
    public let list: MarkdownListMarkerGeometry
    public let checkboxRange: NSRange
    public let stateRange: NSRange
    public let contentRange: NSRange
    public let isCompleted: Bool

    public init?(in source: NSString, line: NSRange) {
        guard line.location >= 0, line.location <= source.length,
              line.length >= 0, line.length <= source.length - line.location else { return nil }
        let line = Self.withoutLineEnding(line, in: source)
        guard let list = MarkdownListMarkerGeometry(in: source, line: line) else { return nil }
        self.init(in: source, line: line, list: list)
    }

    init?(in source: NSString, line: NSRange, list: MarkdownListMarkerGeometry) {
        let start = list.contentLocation
        let end = NSMaxRange(line)
        guard list.hasSeparatingWhitespace, start + 3 <= end,
              source.character(at: start) == 0x5B, source.character(at: start + 2) == 0x5D,
              start + 3 == end || Self.isHorizontalWhitespace(source.character(at: start + 3)) else { return nil }

        let state = source.character(at: start + 1)
        let completed = state == 0x78 || state == 0x58
        guard completed || Self.isHorizontalWhitespace(state) else { return nil }
        let contentStart = min(start + 4, end)
        self.list = list
        checkboxRange = NSRange(location: start, length: 3)
        stateRange = NSRange(location: start + 1, length: 1)
        contentRange = NSRange(location: contentStart, length: end - contentStart)
        isCompleted = completed
    }

    private static func withoutLineEnding(_ line: NSRange, in source: NSString) -> NSRange {
        var end = NSMaxRange(line)
        while end > line.location {
            let unit = source.character(at: end - 1)
            guard unit == 0x0A || unit == 0x0D else { break }
            end -= 1
        }
        return NSRange(location: line.location, length: end - line.location)
    }

    private static func isHorizontalWhitespace(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x09
    }
}

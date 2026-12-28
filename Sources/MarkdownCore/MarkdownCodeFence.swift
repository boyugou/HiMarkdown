import Foundation

/// The opening fence of a code block, and what decides where the block ends.
public struct MarkdownCodeFence: Equatable, Sendable {
    /// A backtick or a tilde.
    public let marker: unichar
    public let count: Int
    /// Where the run of markers starts.
    public let location: Int
    /// The column of the run. A line of code loses up to this much indentation.
    public let column: Int
    /// The content column of the list item that holds the block, or 0 outside of a list.
    public let itemColumn: Int
    /// Whether only the list item makes this a fence: it stands behind the item's marker, or it is
    /// indented by four or more columns. Such a block ends with the item. Another fence needs its
    /// closer even in a list, because its code is often not indented like the item.
    public let endsWithItem: Bool

    /// Four columns of indentation make a line code instead of a fence.
    static let maximumIndent = 3

    /// The fence that starts at `location`, in the line that ends at `end`. Backticks behind a run
    /// of backticks make it inline code.
    init?(in source: NSString, at location: Int, end: Int, column: Int, itemColumn: Int, endsWithItem: Bool) {
        // A byte order mark can stand in front of the first line and its indentation.
        var location = location
        var marker: unichar = 0x20
        while location < end {
            marker = source.character(at: location)
            guard marker == 0x20 || marker == 0x09 || marker == 0xFEFF else { break }
            location += 1
        }
        guard marker == 0x60 || marker == 0x7E else { return nil }
        var cursor = location + 1
        while cursor < end, source.character(at: cursor) == marker { cursor += 1 }
        let count = cursor - location
        guard count >= 3 else { return nil }
        if marker == 0x60 {
            while cursor < end {
                if source.character(at: cursor) == marker { return nil }
                cursor += 1
            }
        }
        self.marker = marker
        self.count = count
        self.location = location
        self.column = column
        self.itemColumn = itemColumn
        self.endsWithItem = endsWithItem
    }

    /// The fence behind the marker of a list item, as in `- ```swift`.
    init?(behind marker: MarkdownListMarkerGeometry, in source: NSString, line: NSRange) {
        self.init(
            in: source, at: marker.contentLocation, end: NSMaxRange(line),
            column: marker.contentColumn, itemColumn: marker.contentColumn, endsWithItem: true
        )
    }

    /// Whether a line that is not blank ends the block because it is outside of the list item.
    public func isOutsideItem(_ line: NSRange, in source: NSString) -> Bool {
        endsWithItem && MarkdownListMarkerGeometry.leadingIndent(in: source, line: line).column < itemColumn
    }

    /// Whether `line` is the closing fence: nothing but a run at least as long as the opening one.
    public func isClosed(by line: NSRange, in source: NSString) -> Bool {
        let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line)
        guard indent.length <= Self.maximumIndent || indent.column - itemColumn <= Self.maximumIndent else {
            return false
        }
        let end = NSMaxRange(line)
        var cursor = line.location + indent.length
        let start = cursor
        while cursor < end, source.character(at: cursor) == marker { cursor += 1 }
        guard cursor - start >= count else { return false }
        while cursor < end, source.character(at: cursor) == 0x20 || source.character(at: cursor) == 0x09 { cursor += 1 }
        return cursor == end
    }
}

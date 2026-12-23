import Foundation

/// What the lines above decide about a line: the list item that it belongs to, and the text or
/// code that it goes on with.
///
/// The text of a list item is read from the item's content column, so four spaces below `1. a`
/// begin a paragraph of that item and not a code block. An item stays open through blank lines
/// until a line with less indentation follows.
struct MarkdownLineContext: Equatable {
    /// The content columns of the open list items, outermost first.
    private var itemColumns: [Int] = []
    /// The last item, while its content column is not known. The items of a flat list never need it.
    private var latestItem: NSRange?
    /// Whether the line directly above holds text of a paragraph or list item.
    var followsText = false
    /// Whether the last line that is not blank is indented code.
    var followsIndentedCode = false

    /// Closes the items that a line with this indentation is outside of. Returns the content column
    /// of the innermost item that is left, or 0 outside of a list.
    mutating func enterLine(atColumn column: Int, in source: NSString) -> Int {
        if column == 0 {
            itemColumns.removeAll(keepingCapacity: true)
            latestItem = nil
            return 0
        }
        settle(in: source)
        while let last = itemColumns.last, last > column { itemColumns.removeLast() }
        return itemColumns.last ?? 0
    }

    /// Opens the item of a line that has just been entered.
    mutating func openItem(_ line: NSRange) {
        latestItem = line
    }

    /// Makes two contexts comparable, and independent of the text that they were read from.
    mutating func settle(in source: NSString) {
        guard let line = latestItem else { return }
        latestItem = nil
        if let marker = MarkdownListMarkerGeometry(in: source, line: line) { itemColumns.append(marker.contentColumn) }
    }
}

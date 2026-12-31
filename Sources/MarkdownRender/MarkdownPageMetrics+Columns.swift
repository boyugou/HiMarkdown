import CoreGraphics
import Foundation
import MarkdownCore

/// Where the text of lists and quotes starts, measured from the edge of the page column.
extension MarkdownPageMetrics {
    /// TextKit needs positive space between the head and tail of each
    /// paragraph. Otherwise even a short quote can get an unbounded height.
    /// Keep four em for writing, or half the column on very narrow pages.
    var maximumTextIndent: CGFloat {
        guard columnWidth > 0 else { return .greatestFiniteMagnitude }
        return columnWidth - min(columnWidth / 2, 4 * bodySize)
    }

    /// Keep the text and its bars on the same levels. Deep nesting remains
    /// intact in the source and reappears as the column widens.
    func visibleQuoteDepth(_ depth: Int) -> Int {
        guard columnWidth > 0 else { return depth }
        let room = min(columnWidth / 2, max(quoteIndent, columnWidth - 5 * bodySize))
        guard CGFloat(depth) * quoteIndent > room else { return depth }
        return Int(room / quoteIndent)
    }

    /// Where the text of an item starts whose level is `depth`, 0 for the outermost.
    func listTextIndent(depth: Int) -> CGFloat {
        min(maximumTextIndent, listTextIndent + CGFloat(depth) * listLevelIndent)
    }

    /// Where everything inside an item starts: paragraphs, quotes, code, tables, pictures.
    func contentIndent(in enclosure: MarkdownListIndent.DepthResolver.Enclosure?, source: NSString) -> CGFloat {
        guard let enclosure else { return 0 }
        let line = source.paragraphRange(for: NSRange(location: enclosure.itemLocation, length: 0))
        let item = NSRange(
            location: enclosure.itemLocation, length: NSMaxRange(line) - enclosure.itemLocation
        )
        let isNumberedTask = enclosure.marker
            .numberRange != nil && MarkdownTaskListMarker(in: source, line: item) != nil
        return min(maximumTextIndent, listTextIndent(depth: enclosure.level - 1) + (isNumberedTask ? checkboxWidth : 0))
    }

    /// Where the text of a quote starts: behind the bars of all quotes around it, and in a list
    /// item at the text of the item.
    func quoteTextIndent(
        ofLineAt start: Int, depth: Int, source: NSString, lists: inout MarkdownListIndent.DepthResolver
    ) -> CGFloat {
        let bars = CGFloat(visibleQuoteDepth(depth)) * quoteIndent
        guard start < source.length, [0x20, 0x09].contains(source.character(at: start)) else { return bars }
        let item = contentIndent(in: lists.enclosure(ofLineAt: start), source: source)
        return min(maximumTextIndent, item + bars)
    }
}

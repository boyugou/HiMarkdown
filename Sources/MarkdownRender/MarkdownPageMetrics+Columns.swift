import CoreGraphics
import Foundation
import MarkdownCore

/// Where the text of lists and quotes starts, measured from the edge of the page column.
extension MarkdownPageMetrics {
    /// Where the text of an item starts whose level is `depth`, 0 for the outermost.
    func listTextIndent(depth: Int) -> CGFloat {
        listTextIndent + CGFloat(depth) * listLevelIndent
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
        return listTextIndent(depth: enclosure.level - 1) + (isNumberedTask ? checkboxWidth : 0)
    }

    /// Where the text of a quote starts: behind the bars of all quotes around it, and in a list
    /// item at the text of the item.
    func quoteTextIndent(
        ofLineAt start: Int, depth: Int, source: NSString, lists: inout MarkdownListIndent.DepthResolver
    ) -> CGFloat {
        let bars = CGFloat(depth) * quoteIndent
        guard start < source.length, [0x20, 0x09].contains(source.character(at: start)) else { return bars }
        return contentIndent(in: lists.enclosure(ofLineAt: start), source: source) + bars
    }
}

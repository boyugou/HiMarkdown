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

    /// Code, including a wrapped continuation, needs a writing column
    /// after both the optional number gutter and the panel insets.
    var minimumCodeWidth: CGFloat { min(columnWidth / 2, 2 * bodySize) }

    /// Nesting inside a list starts at the item, not the page edge. Keep
    /// two distinct positions for a quote and a nested callout even if the
    /// bars must move closer together. Only the presentation is compressed.
    struct QuoteColumn {
        let origin: CGFloat
        let step: CGFloat
        let room: CGFloat

        func visibleDepth(_ depth: Int) -> Int {
            guard step > 0 else { return 0 }
            guard CGFloat(depth) * step > room else { return depth }
            return Int(room / step)
        }

        func leading(at depth: Int) -> CGFloat {
            origin + CGFloat(visibleDepth(depth)) * step
        }
    }

    func quoteColumn(after item: CGFloat = 0) -> QuoteColumn {
        guard columnWidth > 0 else { return QuoteColumn(origin: item, step: quoteIndent, room: .infinity) }
        let origin = min(item, max(0, maximumTextIndent - quoteIndent))
        let room = min(columnWidth / 2, max(quoteIndent, columnWidth - 5 * bodySize), maximumTextIndent - origin)
        return QuoteColumn(origin: origin, step: min(quoteIndent, room / 2), room: room)
    }

    func quoteColumn(
        ofLineAt start: Int, source: NSString, lists: inout MarkdownListIndent.DepthResolver
    ) -> QuoteColumn {
        guard start < source.length, [0x20, 0x09].contains(source.character(at: start)) else { return quoteColumn() }
        return quoteColumn(after: contentIndent(in: lists.enclosure(ofLineAt: start), source: source))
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
        quoteColumn(ofLineAt: start, source: source, lists: &lists).leading(at: depth)
    }
}

import MarkdownCore
import PlatformKit

/// Everything in a list item starts at the text of the item.
extension MarkdownAttributeRenderer {
    /// How far a block that stands in a list item moves in. 0 outside of lists.
    func itemIndent(
        of block: MarkdownBlock, source: NSString, lists: inout MarkdownListIndent.DepthResolver
    ) -> CGFloat {
        let start = block.sourceRange.location
        if block.startsWithinLine(of: source) {
            // The marker of the item stands in front of the block.
            let line = source.lineRange(for: NSRange(location: start, length: 0))
            guard MarkdownListMarkerGeometry(in: source, line: line) != nil else { return 0 }
            return metrics.listTextIndent(depth: lists.depth(of: line))
        }
        guard start < source.length, [0x20, 0x09].contains(source.character(at: start)) else { return 0 }
        return metrics.contentIndent(in: lists.enclosure(ofLineAt: start), source: source)
    }

    /// Lays out the further lines and paragraphs of list items, and of definitions.
    func applyItemParagraphStyles(
        to attributed: NSMutableAttributedString,
        blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex?,
        spans: [MarkdownSpan],
        source: NSString,
        restrictedTo: NSRange?
    ) {
        var lists = MarkdownListIndent.DepthResolver(source: source)
        let indices = restrictedTo.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? blocks.indices
        for index in indices {
            let line = blocks[index].sourceRange
            guard line.length > 0, [0x20, 0x09].contains(source.character(at: line.location)) else { continue }
            let textIndent: CGFloat
            switch blocks[index].kind {
            case .blank:
                guard let item = itemAroundLineAfterHardBreak(
                    at: index, in: blocks, spans: spans, source: source, lists: &lists
                ) else { continue }
                textIndent = metrics.contentIndent(in: item, source: source)
            case .paragraph:
                if let item = lists.enclosure(ofLineAt: line.location, continuesText: true) {
                    textIndent = metrics.contentIndent(in: item, source: source)
                } else if continuesDescription(at: index, in: blocks, source: source) {
                    textIndent = metrics.listLevelIndent
                } else {
                    continue
                }
            default:
                continue
            }
            // The spaces stay ordinary text with a caret of its own. They stand before the text
            // column instead of pushing the text out of it.
            let prefix = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line)
            let spaces = source.substring(with: NSRange(location: line.location, length: prefix.length)) as NSString
            let width = spaces.size(withAttributes: [.font: bodyFont(ofSize: metrics.bodySize)]).width
            attributed.addAttribute(
                .paragraphStyle,
                value: indentedParagraphStyle(textIndent: textIndent, markerWidth: width),
                range: source.lineRange(for: line)
            )
        }
    }

    /// The item that goes on in the empty line at `index` because the line above ends in a hard
    /// break. Text will be typed there, so the line is not the gap between two blocks.
    func itemAroundLineAfterHardBreak(
        at index: Int, in blocks: [MarkdownBlock], spans: [MarkdownSpan], source: NSString,
        lists: inout MarkdownListIndent.DepthResolver
    ) -> MarkdownListIndent.DepthResolver.Enclosure? {
        let line = blocks[index].sourceRange
        guard index > 0, line.length > 0,
              let end = hardBreakEnd(of: blocks[index - 1], above: line.location, source: source),
              let item = lists.enclosure(ofLineAt: line.location),
              spans.contains(where: { $0.kind == .hardLineBreak && NSMaxRange($0.sourceRange) == end })
        else { return nil }
        return item
    }

    /// Where the text above `start` ends if that text can end in a hard break.
    private func hardBreakEnd(of above: MarkdownBlock, above start: Int, source: NSString) -> Int? {
        switch above.kind {
        case .paragraph, .unorderedListItem, .orderedListItem, .taskListItem: break
        default: return nil
        }
        let end = NSMaxRange(above.sourceRange)
        guard above.sourceRange.length > 0, MarkdownRenderRange.canEndHardBreak(source.character(at: end - 1)),
              NSMaxRange(source.lineRange(for: above.sourceRange)) == start else { return nil }
        return end
    }

    /// Whether an indented paragraph belongs to the description above it.
    func continuesDescription(at index: Int, in blocks: [MarkdownBlock], source: NSString) -> Bool {
        var candidate = index - 1
        while candidate >= 0 {
            let line = blocks[candidate].sourceRange
            switch blocks[candidate].kind {
            case .definitionDescription: return true
            case .blank: candidate -= 1
            case .paragraph where line.length > 0 && [0x20, 0x09].contains(source.character(at: line.location)):
                candidate -= 1
            default: return false
            }
        }
        return false
    }
}

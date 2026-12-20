import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownTableEditor {
    /// Put the caret in parsed content, away from generated blocks and
    /// structural markers such as opening code fences and setext underlines.
    static func writingCaret(
        beside table: NSRange, forward: Bool, in storage: NSAttributedString,
        orderedBlocks: [MarkdownBlock], blockIndex: MarkdownSourceRangeIndex
    ) -> Int? {
        guard MarkdownSelectionRangeValidator.isValid(table, sourceLength: storage.length) else { return nil }
        let boundary = forward ? NSMaxRange(table) : table.location
        let search = forward
            ? NSRange(location: boundary, length: storage.length - boundary)
            : NSRange(location: 0, length: boundary)
        guard search.length > 0 else { return nil }
        let candidates = blockIndex.candidateIndices(touching: search)
        let source = storage.string as NSString
        func resolve(_ candidate: Int) -> Int? {
            let block = orderedBlocks[candidate]
            let start = block.sourceRange.location
            guard NSLocationInRange(start, search), NSMaxRange(block.sourceRange) <= NSMaxRange(search),
                  block.contentRange.length > 0,
                  storage.attribute(.hiMarkdownRenderedTable, at: start, effectiveRange: nil) == nil,
                  storage.attribute(.hiMarkdownQuotedTableSource, at: start, effectiveRange: nil) == nil,
                  storage.attribute(.hiMarkdownLiteralTable, at: start, effectiveRange: nil) == nil,
                  storage.attribute(.hiMarkdownGeneratedBlockLine, at: start, effectiveRange: nil) == nil,
                  let content = editableTableNeighborContent(block, in: source, storage: storage) else { return nil }
            return forward ? content.location : NSMaxRange(content)
        }
        return forward
            ? candidates.lazy.compactMap(resolve).first
            : candidates.reversed().lazy.compactMap(resolve).first
    }

    private static func editableTableNeighborContent(
        _ block: MarkdownBlock,
        in source: NSString,
        storage: NSAttributedString
    ) -> NSRange? {
        switch block.kind {
        case .paragraph, .heading, .unorderedListItem, .orderedListItem, .taskListItem, .indentedCodeBlock:
            return block.contentRange
        case .quote:
            return editableQuotedNeighborContent(block, in: source, storage: storage)
        case .fencedCodeBlock(let language)
            where language?.lowercased() != "mermaid" && language?.lowercased() != "math":
            return block.contentRange
        default:
            return nil
        }
    }

    /// The quote parser carries one marker in its block range. Resolve the
    /// same full marker run the renderer uses, then any structure inside it.
    private static func editableQuotedNeighborContent(
        _ block: MarkdownBlock,
        in source: NSString,
        storage: NSAttributedString
    ) -> NSRange? {
        let marker = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: source)
        let end = NSMaxRange(block.contentRange)
        var start = NSMaxRange(marker.range)
        while start < end, source.character(at: start) == 0x20 || source.character(at: start) == 0x09 { start += 1 }
        guard start < end else { return nil }
        let inner = NSRange(location: start, length: end - start)
        let line = source.substring(with: inner)
        guard !MarkdownBlockMarkerParser.isFenceLine(line) else { return nil }
        if storage.attribute(.hiMarkdownCodeBlock, at: start, effectiveRange: nil) != nil { return inner }
        if line.hasPrefix("[!"), let closing = line.firstIndex(of: "]"),
           MarkdownBlock
               .AlertKind(rawValue: line[line.index(line.startIndex, offsetBy: 2)..<closing].lowercased()) !=
               nil { return nil }
        if let heading = MarkdownBlockMarkerParser.headingMarker(in: line) {
            let content = heading.contentRange
            return content.length > 0 ? NSRange(location: start + content.location, length: content.length) : nil
        }
        let prefix = MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: line)
            ?? MarkdownBlockMarkerParser.taskListCheckbox(in: line).map { NSMaxRange($0.checkboxRange) }
            ?? MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: line)
            ?? MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: line) ?? 0
        return prefix < inner.length ? NSRange(location: start + prefix, length: inner.length - prefix) : nil
    }
}

import Foundation
import MarkdownCore
import MarkdownRender

/// Finds closed code and display-math blocks that a native delete would
/// otherwise join to a neighboring source line in the visual editor.
public enum MarkdownFencedBlockDeletion {
    public static func adjacentMarker(
        in source: NSString, caret: Int, forward: Bool, crossesBlankLines: Bool = false
    ) -> Int? {
        let adjacent = forward ? caret : caret - 1
        guard (0..<source.length).contains(adjacent) else { return nil }
        let unit = source.character(at: adjacent)
        guard unit == 0x0A || unit == 0x0D else { return nil }
        let editedLine = source.lineRange(for: NSRange(location: caret, length: 0))
        if !crossesBlankLines {
            let suffix = NSRange(location: caret, length: NSMaxRange(editedLine) - caret)
            if forward ? caret == editedLine.location : !hasNonWhitespace(in: suffix, source: source) {
                return nil
            }
        }

        let search: NSRange
        if crossesBlankLines {
            search = forward
                ? NSRange(location: adjacent, length: source.length - adjacent)
                : NSRange(location: 0, length: adjacent + 1)
        } else if forward {
            let followingLineStart = NSMaxRange(source.lineRange(for: NSRange(location: adjacent, length: 0)))
            guard followingLineStart < source.length else { return nil }
            search = source.lineRange(for: NSRange(location: followingLineStart, length: 0))
        } else {
            search = source.lineRange(for: NSRange(location: adjacent, length: 0))
        }
        guard let marker = marker(in: source, search: search, forward: forward) else { return nil }
        if forward, !crossesBlankLines {
            let prefix = NSRange(location: editedLine.location, length: caret - editedLine.location)
            if !hasNonWhitespace(in: prefix, source: source),
               canPrependIndentation(source.substring(with: prefix), toFenceAt: marker, source: source) {
                return nil
            }
        }
        return marker
    }

    static func protectsBoundary(of block: NSRange, caret: Int, forward: Bool, edge: MarkdownCodeFenceEdge) -> Bool {
        if edge == (forward ? .opening : .closing) {
            return forward ? caret < block.location : NSMaxRange(block) < caret
        }
        return caret > block.location && caret < NSMaxRange(block)
    }

    private static func hasNonWhitespace(in range: NSRange, source: NSString) -> Bool {
        source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: range).location != NSNotFound
    }

    private static func canPrependIndentation(_ indentation: String, toFenceAt marker: Int, source: NSString) -> Bool {
        let originalRange = MarkdownBlockEditor.lineContentRange(
            in: source, lineRange: source.lineRange(for: NSRange(location: marker, length: 0))
        )
        let original = source.substring(with: originalRange)
        let joined = indentation + original
        let quote = MarkdownBlockquote.markerRun(atLineStart: 0, in: original as NSString)
        if quote.depth > 0 {
            return MarkdownBlockquote.markerRun(atLineStart: 0, in: joined as NSString).depth == quote.depth
        }
        if source.character(at: marker) == 0x24 {
            return !joined.hasPrefix("    ") && !joined.hasPrefix("\t")
        }
        return MarkdownParser.fenceOpener(inLine: joined) != nil
    }

    public static func openingMarker(in selection: NSRange, source: NSString) -> Int? {
        guard selection.length > 0 else { return nil }
        let line = source.lineRange(for: NSRange(location: selection.location, length: 0))
        return marker(in: source, search: NSIntersectionRange(line, selection), forward: true)
    }

    /// A deletion checks one specific delimiter. A visual selection can
    /// also land inside the body while crossing an invisible delimiter.
    public static func blockRange(
        at marker: Int, matching edge: MarkdownCodeFenceEdge?, source: NSString,
        sourceOrderedBlocks blocks: [MarkdownBlock], index: MarkdownSourceRangeIndex? = nil
    ) -> NSRange? {
        func matches(_ fence: MarkdownQuotedCodeFence, in rows: [MarkdownBlock]) -> Bool {
            switch edge {
            case .opening: NSLocationInRange(marker, rows[fence.openingRow].sourceRange)
            case .closing: NSLocationInRange(marker, rows[fence.closingRow].sourceRange)
            case nil: NSLocationInRange(marker, fence.sourceRange(in: rows))
            }
        }
        let candidates = index?.candidateIndices(touching: NSRange(location: marker, length: 1)) ?? blocks.indices
        for candidate in candidates {
            let block = blocks[candidate]
            guard NSLocationInRange(marker, block.sourceRange) else { continue }
            switch block.kind {
            case .fencedCodeBlock, .mathBlock:
                guard let closing = block.trailingMarkupRange else { continue }
                if let edge {
                    guard let delimiter = edge == .opening ? block.markupRange : closing,
                          NSLocationInRange(marker, delimiter) else { continue }
                }
                return block.sourceRange
            case .quote:
                var start = candidate
                var end = candidate + 1
                while start > 0, blocks[start - 1].kind == .quote { start -= 1 }
                while end < blocks.count, blocks[end].kind == .quote { end += 1 }
                let frames = MarkdownQuotedCodeFence.closedFences(in: blocks, rows: start..<end, source: source)
                return frames.first { matches($0, in: blocks) }?.sourceRange(in: blocks)
            case .alert:
                guard NSLocationInRange(marker, block.contentRange) else { continue }
                let rows = MarkdownQuotedCodeFence.alertBodyRows(in: block.contentRange, source: source)
                let fences = MarkdownQuotedCodeFence.closedFences(in: rows, rows: rows.indices, source: source)
                guard let fence = fences.first(where: { matches($0, in: rows) }) else { continue }
                return MarkdownBlockEditor.lineContentRange(in: source, lineRange: fence.sourceRange(in: rows))
            default:
                continue
            }
        }
        return nil
    }

    private static func marker(in source: NSString, search: NSRange, forward: Bool) -> Int? {
        let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted
        let nearest = source.rangeOfCharacter(
            from: nonWhitespace,
            options: forward ? [] : .backwards, range: search
        )
        guard nearest.location != NSNotFound else { return nil }
        // A backward search locates the line's final non-space character,
        // which can be the language tag on an opening fence.
        let line = source.lineRange(for: nearest)
        let quote = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
        let content = NSRange(location: NSMaxRange(quote.range), length: NSMaxRange(line) - NSMaxRange(quote.range))
        var location = source.rangeOfCharacter(from: nonWhitespace, range: content).location
        guard location != NSNotFound else { return nil }
        if quote.depth == 0, let item = MarkdownCodeFence(startingItemOn: line, in: source) { location = item.location }
        switch source.character(at: location) {
        case 0x60, 0x7E, 0x24: return location // ` ~ $
        default: return nil
        }
    }
}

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
        if !crossesBlankLines {
            let editedLine = source.lineRange(for: NSRange(location: caret, length: 0))
            guard source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: editedLine).location != NSNotFound else {
                // Joining an empty line leaves the fence on a line of its own.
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
        return marker(in: source, search: search, forward: forward)
    }

    public static func openingMarker(in selection: NSRange, source: NSString) -> Int? {
        guard selection.length > 0 else { return nil }
        let line = source.lineRange(for: NSRange(location: selection.location, length: 0))
        return marker(in: source, search: NSIntersectionRange(line, selection), forward: true)
    }

    public static func blockRange(
        at marker: Int, opening: Bool, source: NSString, sourceOrderedBlocks blocks: [MarkdownBlock],
        index: MarkdownSourceRangeIndex? = nil
    ) -> NSRange? {
        let candidates = index?.candidateIndices(touching: NSRange(location: marker, length: 1)) ?? blocks.indices
        for candidate in candidates {
            let block = blocks[candidate]
            guard NSLocationInRange(marker, block.sourceRange) else { continue }
            switch block.kind {
            case .fencedCodeBlock, .mathBlock:
                guard let closing = block.trailingMarkupRange,
                      let delimiter = opening ? block.markupRange : closing,
                      NSLocationInRange(marker, delimiter) else { continue }
                return block.sourceRange
            case .quote:
                var start = candidate
                var end = candidate + 1
                while start > 0, blocks[start - 1].kind == .quote { start -= 1 }
                while end < blocks.count, blocks[end].kind == .quote { end += 1 }
                let frames = MarkdownQuotedCodeFence.closedFences(in: blocks, rows: start..<end, source: source)
                return frames.first { (opening ? $0.openingRow : $0.closingRow) == candidate }?.sourceRange(in: blocks)
            case .alert:
                guard NSLocationInRange(marker, block.contentRange) else { continue }
                let rows = MarkdownQuotedCodeFence.alertBodyRows(in: block.contentRange, source: source)
                let fences = MarkdownQuotedCodeFence.closedFences(in: rows, rows: rows.indices, source: source)
                guard let fence = fences.first(where: {
                    NSLocationInRange(marker, rows[opening ? $0.openingRow : $0.closingRow].sourceRange)
                }) else { continue }
                return MarkdownBlockEditor.lineContentRange(in: source, lineRange: fence.sourceRange(in: rows))
            default:
                continue
            }
        }
        return nil
    }

    private static func marker(in source: NSString, search: NSRange, forward: Bool) -> Int? {
        let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted
        var location = source.rangeOfCharacter(
            from: nonWhitespace,
            options: forward ? [] : .backwards, range: search
        ).location
        guard location != NSNotFound else { return nil }
        if forward, source.character(at: location) == 0x3E {
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            let quote = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
            guard quote.depth > 0 else { return nil }
            let content = NSRange(location: NSMaxRange(quote.range), length: NSMaxRange(line) - NSMaxRange(quote.range))
            location = source.rangeOfCharacter(from: nonWhitespace, range: content).location
            guard location != NSNotFound else { return nil }
        }
        switch source.character(at: location) {
        case 0x60, 0x7E, 0x24: return location // ` ~ $
        default: return nil
        }
    }
}

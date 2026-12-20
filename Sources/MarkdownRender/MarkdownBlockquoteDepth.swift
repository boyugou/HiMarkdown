import Foundation
import MarkdownCore

/// Shared analysis of a blockquote line's leading `>` markers, used by both the
/// renderer (to conceal the markers and indent by depth) and the text view (to
/// draw one accent bar per nesting level). Keeping the scan in one place means
/// the indentation and the bars always agree on depth.
public enum MarkdownBlockquote {
    public struct MarkerRun {
        public let depth: Int
        public let range: NSRange
        public let lastMarkerLocation: Int

        func isEmpty(on block: MarkdownBlock) -> Bool {
            depth > 0 && NSMaxRange(range) == NSMaxRange(block.sourceRange)
        }
    }

    /// The nesting depth and the source range of the full leading marker run
    /// for the blockquote line beginning at `lineStart`.
    ///
    /// Recognizes the CommonMark form: up to three leading spaces, then a run of
    /// `>` markers each optionally followed by a space or tab (`>`, `> > `,
    /// `>>`, …). `depth` is the count of `>`; `range` spans from `lineStart`
    /// through the space after the last marker, i.e. everything that should be
    /// concealed. Returns depth 0 with an empty range when the line is not a
    /// blockquote.
    public static func markerRun(atLineStart lineStart: Int, in source: NSString) -> MarkerRun {
        let length = source.length
        guard lineStart >= 0, lineStart < length else {
            return MarkerRun(depth: 0, range: NSRange(location: lineStart, length: 0), lastMarkerLocation: lineStart)
        }

        var index = lineStart
        // Up to three leading spaces are still part of the same blockquote.
        var leadingSpaces = 0
        while index < length, leadingSpaces < 3, source.character(at: index) == 0x20 {
            index += 1
            leadingSpaces += 1
        }

        var depth = 0
        var end = lineStart
        var lastMarkerLocation = lineStart
        while index < length, source.character(at: index) == 0x3E /* > */ {
            depth += 1
            lastMarkerLocation = index
            index += 1
            if index < length {
                let separator = source.character(at: index)
                if separator == 0x20 || separator == 0x09 { index += 1 }
            }
            end = index
        }

        return MarkerRun(
            depth: depth,
            range: NSRange(location: lineStart, length: end - lineStart),
            lastMarkerLocation: lastMarkerLocation
        )
    }

    /// Draw from the rendered marker state so the text and rail cannot commit
    /// on different frames. An alert draws its own innermost accent.
    public static func railDepth(for block: MarkdownBlock, in storage: NSAttributedString, source: NSString) -> Int {
        switch block.kind {
        case .quote:
            let marker = markerRun(atLineStart: block.sourceRange.location, in: source)
            if marker.isEmpty(on: block) {
                guard marker.range.location < storage.length,
                      storage
                          .attribute(.hiMarkdownFrozenBlockMarkup, at: marker.range.location, effectiveRange: nil) != nil
                else {
                    return 0
                }
            }
            return marker.depth
        case .alert:
            return max(0, markerRun(atLineStart: block.sourceRange.location, in: source).depth - 1)
        default:
            return 0
        }
    }
}

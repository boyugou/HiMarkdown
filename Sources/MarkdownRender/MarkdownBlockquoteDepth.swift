import Foundation
import PlatformKit
import MarkdownCore

/// Shared analysis of a blockquote line's leading `>` markers, used by both the
/// renderer (to conceal the markers and indent by depth) and the text view (to
/// draw one accent bar per nesting level). Keeping the scan in one place means
/// the indentation and the bars always agree on depth.
public enum MarkdownBlockquote {
    /// The nesting depth and the source range of the full leading marker run
    /// for the blockquote line beginning at `lineStart`.
    ///
    /// Recognizes the CommonMark form: up to three leading spaces, then a run of
    /// `>` markers each optionally followed by a single space (`>`, `> > `,
    /// `>>`, …). `depth` is the count of `>`; `range` spans from `lineStart`
    /// through the space after the last marker, i.e. everything that should be
    /// concealed. Returns depth 0 with an empty range when the line is not a
    /// blockquote.
    public static func markerRun(atLineStart lineStart: Int, in source: NSString) -> (depth: Int, range: NSRange) {
        let length = source.length
        guard lineStart >= 0, lineStart < length else {
            return (0, NSRange(location: lineStart, length: 0))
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
        while index < length, source.character(at: index) == 0x3E /* > */ {
            depth += 1
            index += 1
            // One optional space after each marker is consumed with it.
            if index < length, source.character(at: index) == 0x20 {
                index += 1
            }
            end = index
        }

        guard depth > 0 else { return (0, NSRange(location: lineStart, length: 0)) }
        return (depth, NSRange(location: lineStart, length: end - lineStart))
    }
}

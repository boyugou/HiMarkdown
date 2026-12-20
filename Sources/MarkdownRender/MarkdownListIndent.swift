import Foundation
import MarkdownCore
import PlatformKit

/// Maps source marker columns to visible list levels for layout and export.
public enum MarkdownListIndent {
    /// Number of leading space/tab characters within `range` of `source`. Counts
    /// UTF-16 units directly (space and tab are each one unit), stopping at the
    /// first non-whitespace unit or the end of the range. Returns 0 for an empty,
    /// `NSNotFound`, or out-of-bounds range.
    public static func leadingWhitespaceColumns(of range: NSRange, in source: NSString) -> Int {
        guard range.location != NSNotFound, NSMaxRange(range) <= source.length else { return 0 }
        var count = 0
        while count < range.length {
            let unit = source.character(at: range.location + count)
            if unit == 0x20 || unit == 0x09 { count += 1 } else { break }
        }
        return count
    }

    public static func depth(of range: NSRange?, in source: NSString) -> Int {
        var resolver = DepthResolver(source: source)
        return resolver.depth(of: range)
    }

    /// Reuses an already-resolved sibling's depth so rendering a long nested
    /// run does not walk back to the parent for each numbered or bulleted row.
    public struct DepthResolver {
        private let source: NSString
        private var resolved: [Int: Int] = [:]

        public init(source: NSString) {
            self.source = source
        }

        public mutating func depth(of markup: NSRange?) -> Int {
            guard let markup, markup.location < source.length else { return 0 }
            var start = 0
            var end = 0
            source.getLineStart(
                &start,
                end: nil,
                contentsEnd: &end,
                for: NSRange(location: markup.location, length: 0)
            )
            guard start == markup.location,
                  let marker = MarkdownListMarkerGeometry(
                      in: source,
                      line: NSRange(location: start, length: end - start)
                  ) else {
                return MarkdownListIndent.leadingWhitespaceColumns(of: markup, in: source) / 2
            }
            if let depth = resolved[start] { return depth }

            var level = 0
            var current = marker
            var cursor = start
            while current.indent > 0, let prior = MarkdownListMarkerGeometry.precedingItem(
                in: source, before: cursor, atOrAbove: current.indent
            ) {
                if prior.marker.indent < current.indent {
                    guard current.indent >= prior.marker.contentColumn else { break }
                    level += 1
                    current = prior.marker
                }
                if let depth = resolved[prior.location] {
                    level += depth
                    break
                }
                cursor = prior.location
            }
            resolved[start] = level
            return level
        }
    }
}

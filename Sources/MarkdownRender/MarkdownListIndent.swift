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
    ///
    /// Everything it finds follows from the source alone, so a render of a few
    /// lines agrees with a render of the whole document.
    public struct DepthResolver {
        /// The list items around a line that is not itself an item.
        public struct Enclosure: Equatable {
            /// How many items contain the line, one inside the other.
            public let level: Int
            /// Where the innermost of them starts, after the markers of a quote.
            public let itemLocation: Int
            public let marker: MarkdownListMarkerGeometry

            public static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.level == rhs.level && lhs.itemLocation == rhs.itemLocation
            }
        }

        private struct Query: Equatable {
            let column: Int
            let quoteDepth: Int
            let continuesText: Bool
        }

        /// A line of the source, or of a quote.
        private struct Place: Hashable {
            let lineStart: Int
            let quoteDepth: Int
        }

        private let source: NSString
        private var resolved: [Int: Int] = [:]
        /// The items found for lines that are not items themselves, so that a long stretch of
        /// indented text is not read again for each of its lines.
        private var itemsContaining: [Place: Item?] = [:]
        private var itemsContinued: [Place: Item?] = [:]
        private var last: (query: Query, lineEnd: Int, enclosure: Enclosure?)?

        public init(source: NSString) {
            self.source = source
        }

        /// - Parameters:
        ///   - markup: Starts where the line starts, or behind the markers of its quote.
        ///   - quoteDepth: The number of those markers.
        public mutating func depth(of markup: NSRange?, quoteDepth: Int = 0) -> Int {
            guard let markup, markup.location < source.length else { return 0 }
            let line = lineContents(at: markup.location)
            guard quoteDepth > 0 || line.location == markup.location,
                  let marker = MarkdownListMarkerGeometry(
                      in: source,
                      line: NSRange(location: markup.location, length: NSMaxRange(line) - markup.location)
                  ) else {
                return MarkdownListIndent.leadingWhitespaceColumns(of: markup, in: source) / 2
            }
            return depth(ofItemAt: markup.location, marker: marker, quoteDepth: quoteDepth)
        }

        private mutating func depth(
            ofItemAt start: Int, marker: MarkdownListMarkerGeometry, quoteDepth: Int
        ) -> Int {
            if let depth = resolved[start] { return depth }
            var level = 0
            var current = marker
            var cursor = lineContents(at: start).location
            while current.indent > 0, let prior = MarkdownListMarkerGeometry.precedingItem(
                in: source, before: cursor, atOrAbove: current.indent, quoteDepth: quoteDepth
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
                cursor = lineContents(at: prior.location).location
            }
            resolved[start] = level
            return level
        }

        /// The list items that contain the line starting at `location`, or nil for a line outside
        /// of every list. A line belongs to an item when it is indented as far as the item's text.
        /// The next line of a paragraph also belongs to it with less, if `continuesText` is set.
        ///
        /// - Parameter location: Where the line starts, or behind the markers of its quote.
        public mutating func enclosure(
            ofLineAt location: Int, quoteDepth: Int = 0, continuesText: Bool = false
        ) -> Enclosure? {
            let line = lineContents(at: location)
            let content = NSRange(location: location, length: max(0, NSMaxRange(line) - location))
            let column = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content).column
            guard column > 0 else { return nil }
            let query = Query(column: column, quoteDepth: quoteDepth, continuesText: continuesText)
            // The line above was no item. Indented alike, both are in the same one.
            if let last, last.query == query, isNextLine(line.location, after: last.lineEnd) {
                self.last?.lineEnd = NSMaxRange(line)
                return last.enclosure
            }
            let item = item(containing: line.location, column: column, quoteDepth: quoteDepth)
                ?? (continuesText ? itemAbove(textAt: line.location, quoteDepth: quoteDepth) : nil)
            let enclosure = item.map {
                Enclosure(
                    level: depth(ofItemAt: $0.location, marker: $0.marker, quoteDepth: quoteDepth) + 1,
                    itemLocation: $0.location,
                    marker: $0.marker
                )
            }
            last = (query, NSMaxRange(line), enclosure)
            return enclosure
        }

        private typealias Item = (location: Int, marker: MarkdownListMarkerGeometry)

        /// Looks up past blank lines and deeper text. An item whose text starts further in than a
        /// line below it has ended there, but the items around it go on.
        private mutating func item(containing start: Int, column: Int, quoteDepth: Int) -> Item? {
            let item = findItem(containing: start, column: column, quoteDepth: quoteDepth)
            itemsContaining[Place(lineStart: start, quoteDepth: quoteDepth)] = .some(item)
            return item
        }

        private func findItem(containing start: Int, column: Int, quoteDepth: Int) -> Item? {
            var column = column
            var start = start
            while let line = content(above: start, quoteDepth: quoteDepth) {
                start = lineContents(at: line.location).location
                if let marker = MarkdownListMarkerGeometry(in: source, line: line) {
                    if marker.contentColumn <= column { return (line.location, marker) }
                    if marker.indent == 0 { return nil }
                    continue
                }
                let leading = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line)
                if leading.length == line.length { continue }
                if leading.column == 0 { return nil }
                // What contains a line that starts no further in contains this one too.
                if leading.column <= column,
                   let known = itemsContaining[Place(lineStart: start, quoteDepth: quoteDepth)] { return known }
                column = min(column, leading.column)
            }
            return nil
        }

        /// The item whose text goes on in the line at `start`, with no blank line between.
        private mutating func itemAbove(textAt start: Int, quoteDepth: Int) -> Item? {
            var walked = [Place(lineStart: start, quoteDepth: quoteDepth)]
            var item: Item?
            while let place = walked.last, let line = content(above: place.lineStart, quoteDepth: quoteDepth),
                  line.length > 0 {
                if let marker = MarkdownListMarkerGeometry(in: source, line: line) {
                    item = (line.location, marker)
                    break
                }
                let leading = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line)
                guard leading.column > 0, leading.length < line.length else { break }
                let above = Place(lineStart: lineContents(at: line.location).location, quoteDepth: quoteDepth)
                if let known = itemsContinued[above] {
                    item = known
                    break
                }
                walked.append(above)
            }
            for place in walked { itemsContinued[place] = .some(item) }
            return item
        }

        /// The line above the one that starts at `start`, without the markers of a quote. Nil at the
        /// start of the document, and where the quote starts or changes its depth.
        private func content(above start: Int, quoteDepth: Int) -> NSRange? {
            guard start > 0 else { return nil }
            let line = lineContents(at: start - 1)
            guard quoteDepth > 0 else { return line }
            let run = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
            guard run.depth == quoteDepth else { return nil }
            let end = NSMaxRange(line)
            let start = min(NSMaxRange(run.range), end)
            return NSRange(location: start, length: end - start)
        }

        private func isNextLine(_ start: Int, after end: Int) -> Bool {
            start == end + 1
                || start == end + 2 && source.character(at: end) == 0x0D && source.character(at: end + 1) == 0x0A
        }

        private func lineContents(at location: Int) -> NSRange {
            var start = 0
            var end = 0
            source.getLineStart(
                &start, end: nil, contentsEnd: &end, for: NSRange(location: min(location, source.length), length: 0)
            )
            return NSRange(location: start, length: end - start)
        }
    }
}

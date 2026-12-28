import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownHTMLExporter {
    /// End of a list run. A run extends across blank lines between items (`- a` /
    /// blank / `- b` stays one list) and absorbs indented continuation paragraphs
    /// (`- a` / blank / `  more` keeps `more` inside the item). A blank or
    /// continuation paragraph is included only when a list item or further
    /// continuation follows; a blank that ends the list is left for the caller's
    /// outer loop. Loose-ness is decided later, per list element, by
    /// `renderNestedList`.
    static func collectListRun(blocks: [MarkdownBlock], from start: Int, in nsSource: NSString) -> Int {
        func isBlank(_ block: MarkdownBlock) -> Bool {
            if case .blank = block.kind { return true }
            return false
        }

        // A block indented by at least one list-content level (two columns) is part of
        // the open item, not a new top-level block. A comment or a definition shows
        // nothing, and must not end the list either.
        func isContinuation(at index: Int) -> Bool {
            let block = blocks[index]
            switch block.kind {
            case .paragraph, .quote, .fencedCodeDelimiter, .indentedCodeBlock,
                 .tableHeaderRow, .tableSeparatorRow, .tableDataRow,
                 .heading, .thematicBreak, .mathBlock, .mathBlockDelimiter, .alert,
                 .htmlComment, .referenceDefinition:
                return lineIndent(of: block, in: nsSource) >= 2
            case .fencedCodeBlock:
                // The code can also be the text of the item.
                return lineIndent(of: block, in: nsSource) >= 2
                    || index > start && blocks[index - 1].contentRange.location == block.sourceRange.location
            default:
                return false
            }
        }

        var end = start
        while end < blocks.count {
            if listMarker(for: blocks[end], in: nsSource) != nil {
                end += 1
            } else if isContinuation(at: end) {
                end += 1
            } else if isBlank(blocks[end]) {
                var lookahead = end
                while lookahead < blocks.count, isBlank(blocks[lookahead]) { lookahead += 1 }
                guard lookahead < blocks.count,
                      listMarker(for: blocks[lookahead], in: nsSource) != nil || isContinuation(at: lookahead)
                else { break }
                end = lookahead
            } else {
                break
            }
        }
        return end
    }

    /// The column where the text of the line starts on which the block begins. A block can begin
    /// behind a comment.
    static func lineIndent(of block: MarkdownBlock, in nsSource: NSString) -> Int {
        let line = nsSource.lineRange(for: NSRange(location: block.sourceRange.location, length: 0))
        return MarkdownListMarkerGeometry.leadingIndent(in: nsSource, line: line).column
    }

    /// The leading number of an ordered-list item, parsed from its markup
    /// (`3. ` -> 3), or `nil` if the markup has no leading digits.
    static func orderedStart(forMarkup markupRange: NSRange?, in nsSource: NSString) -> Int? {
        guard let markupRange, markupRange.location != NSNotFound,
              markupRange.length > 0, NSMaxRange(markupRange) <= nsSource.length else {
            return nil
        }
        let digits = nsSource.substring(with: markupRange)
            .drop { $0 == " " || $0 == "\t" }
            .prefix { $0.isNumber }
        return Int(digits)
    }

    /// The list marker for a block, or `nil` if the block is not a list item.
    /// Ordered items read their separator (`.` vs `)`) from the markup so a
    /// `1.`/`1)` transition opens a new list element.
    static func listMarker(for block: MarkdownBlock, in nsSource: NSString) -> ListMarker? {
        switch block.kind {
        case .unorderedListItem: return .unordered(marker: unorderedMarker(for: block, in: nsSource))
        case .orderedListItem: return .ordered(separator: orderedSeparator(for: block, in: nsSource))
        case .taskListItem(let isCompleted, let isOrdered):
            return isOrdered
                ? .ordered(separator: orderedSeparator(for: block, in: nsSource), checked: isCompleted)
                : .task(checked: isCompleted)
        default: return nil
        }
    }

    /// Reads the `.` or `)` separator from an ordered list item's markup,
    /// defaulting to `.` when the markup is missing or malformed.
    private static func orderedSeparator(for block: MarkdownBlock, in nsSource: NSString) -> Character {
        guard let markupRange = block.markupRange, markupRange.location != NSNotFound,
              NSMaxRange(markupRange) <= nsSource.length else { return "." }
        let markup = nsSource.substring(with: markupRange)
        for character in markup where character == "." || character == ")" {
            return character
        }
        return "."
    }

    /// Reads the bullet character (`-`, `*`, `+`) from an unordered item's
    /// markup; defaults to `-` for malformed markup.
    private static func unorderedMarker(for block: MarkdownBlock, in nsSource: NSString) -> Character {
        guard let markupRange = block.markupRange, markupRange.location != NSNotFound,
              NSMaxRange(markupRange) <= nsSource.length else { return "-" }
        let markup = nsSource.substring(with: markupRange)
        for character in markup where character == "-" || character == "*" || character == "+" {
            return character
        }
        return "-"
    }
}

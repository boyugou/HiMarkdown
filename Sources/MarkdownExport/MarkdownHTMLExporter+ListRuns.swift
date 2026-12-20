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

        // A `.paragraph` indented by at least one list-content level (two spaces)
        // is a continuation of the open item, not a new top-level paragraph.
        // A `.fencedCodeBlock` indented under the marker is also a continuation
        // (CommonMark allows fenced code inside a list item). Per-line blocks
        // covered by a fenced code's source range are skipped on iteration.
        func isContinuation(_ block: MarkdownBlock) -> Bool {
            if case .paragraph = block.kind {
                return leadingWhitespace(of: block.contentRange, in: nsSource) >= 2
            }
            if case .fencedCodeBlock = block.kind {
                return leadingWhitespace(of: block.sourceRange, in: nsSource) >= 2
            }
            if case .fencedCodeDelimiter = block.kind {
                return leadingWhitespace(of: block.sourceRange, in: nsSource) >= 2
            }
            // A `>` blockquote line indented under the marker is a continuation
            // -- CommonMark allows blockquotes inside a list item.
            if case .quote = block.kind {
                return leadingWhitespace(of: block.sourceRange, in: nsSource) >= 2
            }
            // A pipe-table row, heading, thematic break, math block, or alert
            // indented under the marker is part of the item.
            switch block.kind {
            case .tableHeaderRow, .tableSeparatorRow, .tableDataRow,
                 .heading, .thematicBreak, .mathBlock, .mathBlockDelimiter, .alert:
                return leadingWhitespace(of: block.sourceRange, in: nsSource) >= 2
            default: break
            }
            // A 4+-space-indented line that the parser tagged as indented code
            // is a list-item continuation when it sits at or below a list's
            // content column -- needed for `- a\n   - sub\n     more`, where
            // the 5-space `more` falls at the sublist's content column, not
            // four columns past it.
            if case .indentedCodeBlock = block.kind {
                return leadingWhitespace(of: block.sourceRange, in: nsSource) >= 2
            }
            return false
        }

        var end = start
        while end < blocks.count {
            if listMarker(for: blocks[end], in: nsSource) != nil {
                end += 1
            } else if isContinuation(blocks[end]) {
                end += 1
            } else if isBlank(blocks[end]) {
                var lookahead = end
                while lookahead < blocks.count, isBlank(blocks[lookahead]) { lookahead += 1 }
                guard lookahead < blocks.count,
                      listMarker(for: blocks[lookahead], in: nsSource) != nil || isContinuation(blocks[lookahead])
                else { break }
                end = lookahead
            } else {
                break
            }
        }
        return end
    }

    /// Count of leading space/tab characters in a block's content (used to decide
    /// whether a paragraph is indented enough to be a list-item continuation).
    static func leadingWhitespace(of range: NSRange, in nsSource: NSString) -> Int {
        MarkdownListIndent.leadingWhitespaceColumns(of: range, in: nsSource)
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

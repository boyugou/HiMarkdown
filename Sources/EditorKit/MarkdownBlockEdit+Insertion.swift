import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// Puts a new block on lines of its own at the selection, with an empty
    /// line between it and the text on either side. Without that line a rule
    /// turns the paragraph above it into a heading, and a table takes the
    /// paragraph below it in as another row.
    ///
    /// The block goes in front of a line that starts at the caret and below
    /// any other line with text, so inserting never cuts a sentence. Selected
    /// text stays. `makeBlock` receives the line ending to use and returns the
    /// block with the caret's offset in it; without an offset, writing goes on
    /// in the line below.
    static func insertionEdit(
        in source: NSString, selectedRange: NSRange,
        makeBlock: (_ newline: String) -> (block: String, caret: Int?)
    ) -> MarkdownBlockEdit? {
        guard isValidSelectionRange(selectedRange, in: source) else { return nil }
        func isBlank(_ range: NSRange) -> Bool {
            source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: range)
                .location == NSNotFound
        }
        func hasText(inLineAt location: Int) -> Bool {
            !isBlank(source.lineRange(for: NSRange(location: location, length: 0)))
        }

        let location = NSMaxRange(selectedRange)
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let content = lineContentRange(in: source, lineRange: line)
        let isEmptyLine = isBlank(line)
        let goesAbove = !isEmptyLine && selectedRange.length == 0 && location == line.location
        let goesBelow = !isEmptyLine && !goesAbove
        let target = isEmptyLine
            ? content
            : NSRange(location: goesAbove ? line.location : NSMaxRange(content), length: 0)

        let newline = lineEndingBeforeInsertion(in: source, insertionLocation: location)
            ?? MarkdownLineEndingInference.lineEnding(in: source, startingAt: location, before: source.length) ?? "\n"
        let (block, caret) = makeBlock(newline)
        let hasTextAbove = goesBelow || line.location > 0 && hasText(inLineAt: line.location - 1)
        let hasTextBelow = goesAbove || NSMaxRange(line) < source.length && hasText(inLineAt: NSMaxRange(line))
        let needsLineBelow = goesAbove || caret == nil && NSMaxRange(target) == source.length
        let prefix = (goesBelow ? newline : "") + (hasTextAbove ? newline : "")
        let suffix = (needsLineBelow ? newline : "") + (hasTextBelow ? newline : "")
        let terminator = suffix.isEmpty ? NSMaxRange(line) - NSMaxRange(content) : newline.utf16.count
        let start = target.location + prefix.utf16.count
        return MarkdownBlockEdit(
            replacementRange: target, replacementString: prefix + block + suffix,
            selectedRangeAfterEdit: NSRange(
                location: start + (caret ?? block.utf16.count + terminator), length: 0
            )
        )
    }

    /// A table to fill in: a header row and one row for each entry of `rows`.
    /// The caret after the edit is at the start of the table.
    static func tableInsertionEdit(
        text: String, selectedRange: NSRange, header: [String], rows: [[String]]
    ) -> MarkdownBlockEdit? {
        guard !header.isEmpty else { return nil }
        let widths = header.indices.map { column in
            ([header] + rows).map { column < $0.count ? $0[column].count : 0 }.max().map { max(3, $0) } ?? 3
        }
        func line(_ cells: [String], padding: Character = " ") -> String {
            "| " + widths.enumerated().map { column, width in
                let cell = column < cells.count ? cells[column] : ""
                return cell + String(repeating: padding, count: max(0, width - cell.count))
            }.joined(separator: " | ") + " |"
        }
        return insertionEdit(in: text as NSString, selectedRange: selectedRange) { newline in
            (([line(header), line([], padding: "-")] + rows.map { line($0) }).joined(separator: newline), 0)
        }
    }
}

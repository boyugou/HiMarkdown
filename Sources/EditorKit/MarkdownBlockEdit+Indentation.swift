import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    private static var indentationUnit: String { "  " }

    static func indentationEdit(
        text: String,
        selectedRange: NSRange,
        direction: MarkdownBlockIndentationDirection
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else {
            return nil
        }

        let affectedRange = affectedLineRange(in: source, selectedRange: selectedRange)
        let affectedText = source.substring(with: affectedRange)
        let lines = splitLinesPreservingEndings(affectedText)
        if let listEdit = MarkdownListIndentation.edit(
            in: source,
            affectedLines: affectedRange,
            selection: selectedRange,
            direction: direction
        ) {
            return listEdit
        }
        var editedLines: [String] = []
        var changedLineCount = 0

        for line in lines {
            let editedLine = indentationEditedLine(line, direction: direction)
            if editedLine != line {
                changedLineCount += 1
            }
            editedLines.append(editedLine)
        }

        guard changedLineCount > 0 else {
            return nil
        }

        let replacement = editedLines.joined()
        let delta = (replacement as NSString).length - affectedRange.length
        let selectionShift = indentationSelectionShift(
            source: source,
            selectedRange: selectedRange,
            affectedRange: affectedRange,
            direction: direction
        )

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: blockEditSelection(
                selectedRange: selectedRange,
                affectedRange: affectedRange,
                selectionShift: selectionShift,
                delta: delta
            )
        )
    }

    static func isListIndentationPosition(in text: String, selectedRange: NSRange) -> Bool {
        let source = text as NSString
        return isValidSelectionRange(selectedRange, in: source)
            && MarkdownListIndentation.isListItem(in: source, at: selectedRange.location)
    }

    private static func indentationEditedLine(
        _ line: String,
        direction: MarkdownBlockIndentationDirection
    ) -> String {
        guard isIndentableMarkdownBlock(line) else {
            return line
        }

        let leading = leadingWhitespaceCount(line)
        let target = targetLeadingWhitespaceCount(current: leading, direction: direction)
        guard target != leading else {
            return line
        }
        let rest = String(line.dropFirst(leading))
        return String(repeating: " ", count: target) + rest
    }

    private static func leadingWhitespaceCount(_ line: String) -> Int {
        var count = 0
        for character in line {
            if character == " " || character == "\t" { count += 1 } else { break }
        }
        return count
    }

    /// Snaps indentation to the 2-space grid so indent and outdent are clean
    /// inverses: indent moves to the next grid column above the current one, and
    /// outdent to the grid column below — an off-grid indent (e.g. a stray single
    /// space) is normalized rather than shifted by one column at a time.
    private static func targetLeadingWhitespaceCount(
        current: Int,
        direction: MarkdownBlockIndentationDirection
    ) -> Int {
        let unit = indentationUnit.count
        switch direction {
        case .indent:
            return (current / unit + 1) * unit
        case .outdent:
            guard current > 0 else { return 0 }
            let level = current % unit == 0 ? current / unit - 1 : current / unit
            return max(0, level) * unit
        }
    }

    private static func indentationSelectionShift(
        source: NSString,
        selectedRange: NSRange,
        affectedRange: NSRange,
        direction: MarkdownBlockIndentationDirection
    ) -> Int {
        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        guard lineRange.location == affectedRange.location else {
            return 0
        }

        let firstLine = source.substring(with: lineContentRange(in: source, lineRange: lineRange))
        // The shift only applies when the first line was actually (out)dented;
        // a non-indentable first line (e.g. a plain paragraph above an
        // indentable list item in the selection) is left unchanged by
        // indentationEditedLine, so the caret must not move. It mirrors the same
        // grid snap so the caret tracks the line's new leading-whitespace width.
        guard isIndentableMarkdownBlock(firstLine) else {
            return 0
        }
        let leading = leadingWhitespaceCount(firstLine)
        return targetLeadingWhitespaceCount(current: leading, direction: direction) - leading
    }

    private static func isIndentableMarkdownBlock(_ line: String) -> Bool {
        let source = line as NSString
        let lineWithoutEnding = source.substring(with: lineContentRange(
            in: source,
            lineRange: NSRange(location: 0, length: source.length)
        ))
        return MarkdownBlockMarkerParser.blockquoteMarker(in: lineWithoutEnding) != nil
    }
}

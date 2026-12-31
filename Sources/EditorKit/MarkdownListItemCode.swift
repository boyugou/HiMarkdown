import Foundation
import MarkdownCore

/// Typing and deleting in the code of a list item that starts with a fence, as in `- ```swift`.
///
/// Such code ends at the first line with less indentation than the text of the item. That
/// indentation belongs to the document and not to the code. A change that takes it away from one
/// line would turn the rest of the code into text, and its closing fence into an opening one.
public enum MarkdownListItemCode {
    /// The white space that `text`, typed over `range`, needs in front of it to be code.
    public static func missingIndentation(
        before range: NSRange, typing text: String, in source: NSString
    ) -> String? {
        guard MarkdownBlockEditor.isValidSelectionRange(range, in: source) else { return nil }
        let line = Line(at: range.location, in: source)
        let before = NSRange(location: line.start, length: range.location - line.start)
        let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: before)
        // This runs for typed text, so look at the line above before reading the document.
        guard indent.length == before.length, !text.contains(where: \.isNewline),
              codeMayReach(column: indent.column + 1, above: line.start, in: source),
              let written = pasted(text, over: range, in: source), written != text else { return nil }
        // A leading combining mark can join the last space into a single
        // grapheme. The inserted prefix is measured in source units.
        let extra = written.utf16.count - text.utf16.count
        return extra > 0 ? (written as NSString).substring(to: extra) : nil
    }

    /// What to do instead of deleting `range`, or nil if the deletion is right as it is.
    /// - Parameter caret: Where the caret is, which tells the direction of the deletion.
    public static func deletionEdit(of range: NSRange, caret: Int, in source: NSString) -> MarkdownBlockEdit? {
        guard range.length > 0, MarkdownBlockEditor.isValidSelectionRange(range, in: source),
              MarkdownBlockEditor.isValidSelectionRange(NSRange(location: caret, length: 0), in: source)
        else { return nil }
        let first = Line(at: range.location, in: source)
        let last = Line(at: NSMaxRange(range), in: source)
        // Every line of such code has at least two columns of indentation.
        guard first.isBlank || first.indent.column >= 2, last.isBlank || last.indent.column >= 2,
              !(first.isBlank && last.isBlank && first.start != last.start),
              let fence = fence(ofCodeIn: range, in: source) else { return nil }

        guard first.start == last.start, NSMaxRange(range) <= first.start + first.indent.length else {
            return joining(range, last: last, column: fence.itemColumn, in: source)
        }
        let before = NSRange(location: first.start, length: range.location - first.start)
        let after = NSRange(
            location: NSMaxRange(range), length: first.start + first.indent.length - NSMaxRange(range)
        )
        let kept = MarkdownListMarkerGeometry.leadingIndent(in: source, line: before).column + after.length
        guard kept < fence.itemColumn else { return nil }

        // Backspace in the indentation joins the line to the one above.
        let above = Line(at: first.start - 1, in: source)
        guard caret == NSMaxRange(range), above.start > fence.location else {
            return first.isBlank
                ? nil
                : MarkdownBlockEdit(
                    replacementRange: NSRange(location: caret, length: 0),
                    replacementString: "",
                    selectedRangeAfterEdit: NSRange(location: caret, length: 0)
                )
        }
        let gap = NSRange(location: above.contentEnd, length: first.start - above.contentEnd)
        return joining(gap, last: first, column: fence.itemColumn, in: source)
    }

    /// Pasted text as it has to be written over `range` to stay in the code, or nil outside of the
    /// code of a list item.
    public static func pasted(_ text: String, over range: NSRange, in source: NSString) -> String? {
        guard MarkdownBlockEditor.isValidSelectionRange(range, in: source),
              let fence = fence(ofCodeIn: range, in: source) else { return nil }
        return indenting(text, over: range, toColumn: fence.itemColumn, in: source)
    }

    /// Pasted text as it has to be written over `range` to stay in the code of an item whose text
    /// starts at `column`. Lines keep their indentation relative to each other.
    static func indenting(_ text: String, over range: NSRange, toColumn column: Int, in source: NSString) -> String {
        let first = Line(at: range.location, in: source)
        let last = Line(at: NSMaxRange(range), in: source)
        let before = NSRange(location: first.start, length: range.location - first.start)
        let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: before)
        let rest = source.substring(with: NSRange(
            location: NSMaxRange(range), length: last.contentEnd - NSMaxRange(range)
        ))
        func isBlank(_ text: String) -> Bool { text.allSatisfy { $0 == " " || $0 == "\t" } }
        func missing(before content: String, at start: Int, isLast: Bool) -> String {
            var columns = column - start
            if isBlank(content) {
                guard isLast, !isBlank(rest) else { return "" }
                // The text behind the paste brings its own indentation.
                let line = (content + rest) as NSString
                columns -= MarkdownListMarkerGeometry.leadingIndent(
                    in: line, line: NSRange(location: 0, length: line.length)
                ).column
            }
            return String(repeating: " ", count: max(0, columns))
        }

        let pasted = text as NSString
        let start = indent.length == before.length ? indent.column : column
        var result = ""
        var endsWithLineBreak = true
        for (index, line) in SourceLineIndex(text).lines.enumerated() {
            endsWithLineBreak = line.fullRange.length > line.contentRange.length
            let content = pasted.substring(with: line.contentRange)
            result += missing(before: content, at: index > 0 ? 0 : start, isLast: !endsWithLineBreak)
            result += pasted.substring(with: line.fullRange)
        }
        return endsWithLineBreak ? result + missing(before: "", at: text.isEmpty ? start : 0, isLast: true) : result
    }

    private struct Line {
        let start: Int
        let contentEnd: Int
        let indent: (length: Int, column: Int)

        init(at location: Int, in source: NSString) {
            let range = source.lineRange(for: NSRange(location: location, length: 0))
            let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: range)
            start = range.location
            contentEnd = NSMaxRange(content)
            indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content)
        }

        var isBlank: Bool { start + indent.length == contentEnd }
    }

    /// Deletes `range` with the indentation of its last line. What is left of the line has the
    /// indentation of the item.
    private static func joining(
        _ range: NSRange, last: Line, column: Int, in source: NSString
    ) -> MarkdownBlockEdit? {
        let first = Line(at: range.location, in: source)
        let lastContent = NSRange(location: last.start, length: last.contentEnd - last.start)
        let end = max(
            NSMaxRange(range),
            last.start + MarkdownListMarkerGeometry.leadingLength(in: source, line: lastContent, column: column)
        )
        let before = NSRange(location: first.start, length: range.location - first.start)
        let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: before)
        let missing = indent.length == before.length && end < last.contentEnd ? max(0, column - indent.column) : 0
        guard end > NSMaxRange(range) || missing > 0 else { return nil }
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: range.location, length: end - range.location),
            replacementString: String(repeating: " ", count: missing),
            selectedRangeAfterEdit: NSRange(location: range.location + missing, length: 0)
        )
    }

    /// Whether the nearest text above starts at `column` or behind it, or is an item with a fence.
    private static func codeMayReach(column: Int, above start: Int, in source: NSString) -> Bool {
        var location = start
        while location > 0 {
            let line = Line(at: location - 1, in: source)
            location = line.start
            guard !line.isBlank else { continue }
            if line.indent.column >= max(2, column) { return true }
            let content = NSRange(location: line.start, length: line.contentEnd - line.start)
            guard let marker = MarkdownListMarkerGeometry(in: source, line: content),
                  marker.contentLocation < line.contentEnd else { return false }
            return [0x60, 0x7E].contains(source.character(at: marker.contentLocation))
        }
        return false
    }

    /// The fence of the code that all lines of `range` belong to, if a list item holds the code.
    private static func fence(ofCodeIn range: NSRange, in source: NSString) -> MarkdownCodeFence? {
        let start = source.lineRange(for: NSRange(location: range.location, length: 0)).location
        guard let fence = MarkdownFenceScanner.openFence(in: source, before: start), fence.endsWithItem
        else { return nil }
        var location = start
        repeat {
            let line = Line(at: location, in: source)
            let content = NSRange(location: line.start, length: line.contentEnd - line.start)
            if !line.isBlank, fence.isOutsideItem(content, in: source) || fence.isClosed(by: content, in: source) {
                return nil
            }
            let next = NSMaxRange(source.lineRange(for: NSRange(location: location, length: 0)))
            guard next > location else { break }
            location = next
        } while location <= NSMaxRange(range) && location < source.length
        return fence
    }
}

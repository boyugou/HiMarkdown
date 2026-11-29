import Foundation
import MarkdownCore

/// Sorts the lines that the selection touches alphabetically (case-insensitive,
/// localised). The selection is expanded to whole lines so a partial highlight
/// still reorders the complete lines it covers; after sorting, the reordered
/// block stays selected, excluding any trailing line ending so repeated commands
/// do not accidentally absorb the following line.
///
/// Returns `nil` when the touched range contains fewer than two lines (nothing
/// to reorder) or the selection isn't valid in `text`.
public enum MarkdownLineSortEdit {
    public static func edit(text: String, selectedRange: NSRange, ascending: Bool = true) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard source.length > 0,
              MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        let blockRange = touchedLineRange(for: selectedRange, in: source)
        let blockText = source.substring(with: blockRange)
        let separator = inferredSeparator(in: blockText)
        // Split into whole logical lines, breaking only on CR / LF / CRLF — the
        // same line model as the lineRange expansion above. Swift's `\.isNewline`
        // ALSO breaks on VT, FF, and U+2028/U+2029, which lineRange does not, so
        // splitting that way tore a control character INTERIOR to a line out of
        // its line and replaced it with a newline (silent content corruption).
        // Each element keeps its ending; sort on the ending-stripped content.
        let coreLines = MarkdownBlockEditor.splitLinesPreservingEndings(blockText).map(strippedOfLineEnding)
        let lastUnit = blockRange.length > 0
            ? source.substring(with: NSRange(location: NSMaxRange(blockRange) - 1, length: 1))
            : ""
        let hasTrailingNewline = lastUnit == "\n" || lastUnit == "\r"
        guard coreLines.count >= 2 else { return nil }

        let sortedCore = coreLines.sorted { lhs, rhs in
            let order = lhs.localizedCaseInsensitiveCompare(rhs)
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
        // Already sorted — return nil so the command is a no-op rather than
        // registering an empty edit on the undo stack.
        guard sortedCore != coreLines else { return nil }

        var replacement = sortedCore.joined(separator: separator)
        if hasTrailingNewline { replacement += separator }
        let selectionLength = (replacement as NSString).length - (hasTrailingNewline ? (separator as NSString).length : 0)

        return MarkdownBlockEdit(
            replacementRange: blockRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: blockRange.location, length: selectionLength)
        )
    }

    /// Expands `selectedRange` to cover the full lines it touches, including
    /// the line-ending of the last line when the selection reaches a newline.
    private static func touchedLineRange(for selectedRange: NSRange, in source: NSString) -> NSRange {
        let start = source.lineRange(for: NSRange(location: selectedRange.location, length: 0)).location
        let endProbe = max(selectedRange.location, selectedRange.location + selectedRange.length - 1)
        let endLine = source.lineRange(for: NSRange(location: min(endProbe, source.length - 1), length: 0))
        return NSRange(location: start, length: endLine.location + endLine.length - start)
    }

    /// Drops a trailing CR / LF / CRLF only — never a VT/FF/other character that
    /// `Character.isNewline` would treat as a line break but the editor's line
    /// model keeps as line content.
    private static func strippedOfLineEnding(_ line: String) -> String {
        let ns = line as NSString
        if ns.hasSuffix("\r\n") { return ns.substring(to: ns.length - 2) }
        if ns.hasSuffix("\n") || ns.hasSuffix("\r") { return ns.substring(to: ns.length - 1) }
        return line
    }

    private static func inferredSeparator(in text: String) -> String {
        if text.contains("\r\n") { return "\r\n" }
        if text.contains("\r") { return "\r" }
        return "\n"
    }
}

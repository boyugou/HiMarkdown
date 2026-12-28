import Foundation
import MarkdownCore

/// Tab / Shift+Tab indentation for lines inside a fenced code block. Indents or
/// outdents every line the selection touches by one unit (two spaces). Gated to
/// code-block *content* (not the fence lines, not prose) so the Tab key keeps its
/// normal behavior everywhere else; returns nil when the selection is not inside
/// one fenced code block's content, so the caller falls back to default handling.
public enum MarkdownCodeBlockIndentEdit {
    public static let unit = "  "

    public static func edit(
        text: String,
        selectedRange: NSRange,
        direction: MarkdownBlockIndentationDirection,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard MarkdownBlockEditor.isValidSelectionRange(selectedRange, in: source) else { return nil }

        let affected = MarkdownBlockEditor.affectedLineRange(in: source, selectedRange: selectedRange)
        guard let block = codeBlock(containing: affected, text: text, syntaxOptions: syntaxOptions) else { return nil }
        // Code in a list item ends at a line with less indentation than the item.
        let fence = MarkdownCodeFence(opening: block, in: source)
        let minimumColumn = fence?.endsWithItem == true ? fence?.itemColumn ?? 0 : 0

        let lines = MarkdownBlockEditor.splitLinesPreservingEndings(source.substring(with: affected))
        var edited: [String] = []
        var changed = 0
        var firstLineDelta = 0
        for (index, line) in lines.enumerated() {
            let newLine = indented(line, direction: direction, minimumColumn: minimumColumn)
            if newLine != line { changed += 1 }
            if index == 0 { firstLineDelta = (newLine as NSString).length - (line as NSString).length }
            edited.append(newLine)
        }
        guard changed > 0 else { return nil }

        let replacement = edited.joined()
        let newSelection: NSRange
        if selectedRange.length == 0 {
            // Keep the caret on its line, shifted by that line's indentation change.
            let loc = max(affected.location, selectedRange.location + firstLineDelta)
            newSelection = NSRange(location: loc, length: 0)
        } else {
            // Re-cover the edited lines so a repeated Tab keeps acting on them.
            newSelection = NSRange(location: affected.location, length: (replacement as NSString).length)
        }
        return MarkdownBlockEdit(
            replacementRange: affected,
            replacementString: replacement,
            selectedRangeAfterEdit: newSelection
        )
    }

    private static func indented(
        _ line: String, direction: MarkdownBlockIndentationDirection, minimumColumn: Int
    ) -> String {
        let content = MarkdownLineEndingInference.removingTrailingLineEnding(from: line)
        switch direction {
        case .indent:
            // Don't indent a bare line-ending (blank line) — leave it empty.
            guard !content.isEmpty else { return line }
            let column = leadingColumn(of: content)
            return String(repeating: " ", count: max(0, minimumColumn - column)) + unit + line
        case .outdent:
            let removed = line.hasPrefix(unit) ? unit.count : line.hasPrefix(" ") || line.hasPrefix("\t") ? 1 : 0
            let result = String(line.dropFirst(removed))
            let missing = minimumColumn - leadingColumn(of: result)
            return missing > 0 && removed > 0 ? String(repeating: " ", count: missing) + result : result
        }
    }

    private static func leadingColumn(of line: String) -> Int {
        let text = line as NSString
        return MarkdownListMarkerGeometry.leadingIndent(in: text, line: NSRange(location: 0, length: text.length))
            .column
    }

    /// The fenced code block that every line `affected` touches is a content
    /// line of — i.e. the selection starts at/after the content and its last
    /// line begins before the content ends (so the closing ``` fence line, whose
    /// preceding newline `contentRange` excludes, is never indented).
    private static func codeBlock(
        containing affected: NSRange, text: String, syntaxOptions: MarkdownSyntaxOptions
    ) -> MarkdownBlock? {
        let source = text as NSString
        let lastLineStart = source.lineRange(for: NSRange(
            location: max(affected.location, NSMaxRange(affected) - 1),
            length: 0
        )).location
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(text)
        for block in parsed.blocks {
            guard case .fencedCodeBlock = block.kind else { continue }
            let content = block.contentRange
            if content.length > 0,
               affected.location >= content.location,
               lastLineStart < NSMaxRange(content) {
                return block
            }
        }
        return nil
    }
}

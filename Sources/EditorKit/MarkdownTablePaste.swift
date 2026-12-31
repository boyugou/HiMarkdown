import Foundation
import MarkdownCore
import MarkdownRender

/// Converts tab-separated clipboard text (a spreadsheet selection, which the
/// common spreadsheet apps place on the pasteboard as TSV) into a Markdown pipe
/// table, so pasted tabular data lands as a table.
///
/// Plain text needs at least two tabular rows. An explicit spreadsheet flavor
/// also identifies single-row and single-column selections.
public enum MarkdownTablePaste {
    public static func tableMarkdown(fromPasteboardText text: String, explicitFormat: Bool = false) -> String? {
        guard let rows = MarkdownTabSeparatedText.rows(in: text, explicitFormat: explicitFormat),
              let columnCount = rows.map(\.count).max() else { return nil }

        func renderRow(_ cells: [String]) -> String {
            var padded = cells.map(markdownCell)
            while padded.count < columnCount { padded.append("") }
            return "| " + padded.joined(separator: " | ") + " |"
        }

        let header = renderRow(rows[0])
        let separator = "| " + Array(repeating: "---", count: columnCount).joined(separator: " | ") + " |"
        let body = rows.dropFirst().map(renderRow)
        return ([header, separator] + body).joined(separator: "\n")
    }

    /// TSV carries values, not inline formatting. Leave ordinary text and bare
    /// URLs readable in the source; protect text the inline parser would consume.
    private static func markdownCell(_ value: String) -> String {
        let field = value.trimmingCharacters(in: .whitespaces)
        guard field.utf8.contains(where: { inlineTriggers.contains($0) || $0 == 10 || $0 == 13 }) else {
            return MarkdownTableModel.sourceCell(forEditingText: field)
        }
        let lines = field.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let escaped = lines.indices.map { i -> String in
            let line = String(lines[i])
            // A final backslash before our generated <br> must not escape the tag.
            let needsProtection = (i + 1 < lines.count && line.hasSuffix("\\")) || needsInlineEscapes(line)
            guard needsProtection else { return line }
            var literal = ""
            for scalar in line.unicodeScalars {
                if inlineTriggers.contains(UInt8(exactly: scalar.value) ?? 0) { literal.append("\\") }
                literal.unicodeScalars.append(scalar)
            }
            return literal
        }
        return MarkdownTableModel.sourceCell(forDisplayText: escaped.joined(separator: "<br>"))
    }

    private static let inlineTriggers = Set("\\`*_[]!~^=:<$#".utf8)

    private static func needsInlineEscapes(_ line: String) -> Bool {
        let ns = line as NSString
        return MarkdownParser().parseInlineSpans(line).contains { span in
            if span.kind == .escape, ns.character(at: span.contentRange.location) == 0x7C { return false }
            if case .hashtag = span.kind { return false }
            return span.sourceRange != span.contentRange
        }
    }

    /// Builds one undoable edit for a table pasted into prose. Both the table
    /// rows and their surrounding separators follow the insertion line's ending.
    public static func insertionEdit(
        table: String,
        in source: NSString,
        selection: NSRange,
        preferredEnding: LineEnding = .none
    ) -> MarkdownBlockEdit? {
        guard MarkdownBlockEditor.isValidSelectionRange(selection, in: source) else { return nil }
        let start = selection.location
        let end = NSMaxRange(selection)
        let newline = preferredEnding.stringValue ?? MarkdownLineEndingInference.inferredNewline(
            in: source, lineRange: source.lineRange(for: NSRange(location: start, length: 0)), insertionLocation: start
        )
        func isTerminator(at index: Int) -> Bool {
            let unit = source.character(at: index)
            return unit == 10 || unit == 13
        }
        let prefix = start == 0 || isTerminator(at: start - 1) ? "" : newline
        let suffix = end == source.length || isTerminator(at: end) ? newline : newline + newline
        let clean = MarkdownPasteSanitizer.stripInvisibleControlCharacters(table)
        let rows = newline == "\n" ? clean : clean.replacingOccurrences(of: "\n", with: newline)
        let replacement = prefix + rows + suffix
        return MarkdownBlockEdit(
            replacementRange: selection,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: start + replacement.utf16.count, length: 0)
        )
    }

    /// An open cell accepts plain editable text. The cell commit encodes its
    /// line breaks and pipes when writing it back to the Markdown row.
    public static func sanitizeForSingleCell(_ text: String) -> String {
        MarkdownPasteSanitizer.stripInvisibleControlCharacters(text)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }
}

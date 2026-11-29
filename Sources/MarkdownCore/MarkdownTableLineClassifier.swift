import Foundation

/// Shared "can this line belong to a pipe table" semantics for the display
/// and editing model (`MarkdownTableModel` and the table edit calculators):
/// an UNESCAPED pipe, at least one non-empty cell, and block precedence (a
/// heading/quote/list/fence line is never a table row, however many pipes
/// it contains). Mirrors the parser's acceptance — a divergence lets the
/// model absorb adjacent prose into a table's block range, and a cell
/// commit then rewrites that prose as a `| … |` data row in the source.
/// `MarkdownTableLineParityTests` pins classifier and parser against each
/// other across a fixture sweep.
public enum MarkdownTableLineClassifier {
    public static func isTableLine(_ line: String) -> Bool {
        guard let shape = pipeRowShape(line) else { return false }
        return shape.sawUnescapedPipe && shape.sawCellContent
    }

    /// Whether `line` may CONTINUE an already-open table (one whose header and
    /// separator have been recognized): like `isTableLine`, but also admitting a
    /// content-free pipe row (`|  |  |`, `| |`, `||`) as an empty-cell data row.
    /// A content-free pipe row must NOT start a table or be absorbed standalone
    /// (that is the prose-absorption corruption `isTableLine` guards) — but once
    /// a table is open, an empty row is a valid, editable data row, which is how
    /// the editor inserts a blank row and how GFM treats it. Block and
    /// indentation precedence still apply (a heading/quote/list/fence/indented
    /// line never continues a table).
    public static func isTableContinuationLine(_ line: String) -> Bool {
        guard let shape = pipeRowShape(line) else { return false }
        return shape.sawUnescapedPipe
    }

    /// Shared scan: nil when block or indentation precedence rejects the line
    /// outright (so neither a start nor a continuation), else whether it carries
    /// an unescaped pipe and whether any cell has content.
    private static func pipeRowShape(_ line: String) -> (sawUnescapedPipe: Bool, sawCellContent: Bool)? {
        // Most prose contains no pipe. Its absence rules out both header
        // and continuation rows before trimming or classifying the line.
        guard line.utf8.contains(UInt8(ascii: "|")) else { return nil }
        // Indented-code precedence: 4+ spaces (or a tab) of indentation
        // makes the line code to the parser, pipes notwithstanding.
        var indent = 0
        for character in line {
            if character == " " { indent += 1 } else if character == "\t" { indent = 4 } else { break }
            if indent >= 4 { return nil }
        }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isClaimedByAnotherBlock(trimmed) else { return nil }
        var sawUnescapedPipe = false
        var sawCellContent = false
        var previousWasBackslash = false
        for character in trimmed.unicodeScalars {
            if character == "|", !previousWasBackslash {
                sawUnescapedPipe = true
            } else if character != " ", character != "\t" {
                // Any non-pipe, non-blank character (including an escaped
                // pipe) is cell content; `| |` has none.
                sawCellContent = true
            }
            previousWasBackslash = (character == "\\") && !previousWasBackslash
        }
        return (sawUnescapedPipe, sawCellContent)
    }

    /// Whether the line is shaped like a table separator row (`|---|:--:|`):
    /// pipe- and dash-bearing, with every cell a colon-trimmed dash run.
    /// Mirrors the parser's `isSeparatorRow`; used by the reparse planner's
    /// table-formation detection (a separator fuses pipe-bearing neighbors
    /// into a table the edit window cannot see).
    public static func isSeparatorShaped(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("|"), trimmed.contains("-"), isTableLine(line) else { return false }
        var cells = trimmed.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
        if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            var body = cell.trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { return false }
            if body.hasPrefix(":") { body.removeFirst() }
            if body.hasSuffix(":") { body.removeLast() }
            return !body.isEmpty && body.allSatisfy { $0 == "-" }
        }
    }

    /// Trimmed cell count for a separator-shaped line (empty leading/trailing
    /// cells dropped), or nil when the line is not separator-shaped. The count
    /// the reparse planner compares against a table block's `columnAlignments`
    /// to detect a kept-shape separator whose column count changed. The split
    /// is non-escape-aware to match the planner's fast-path gate semantics.
    public static func separatorColumnCount(_ line: String) -> Int? {
        guard isSeparatorShaped(line) else { return nil }
        var cells = line.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
        if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        return cells.count
    }

    /// Splits a pipe-table row into its trimmed cell strings, matching the
    /// parser's own cell scan: unescaped `|` separates cells, a `\|` / `\\`
    /// stays literal in the cell, and empty outer cells (from leading/trailing
    /// pipes) are dropped. Each returned cell keeps its raw escapes and inline
    /// markup — callers that need display text run it through
    /// `MarkdownTableModel.displayText`. Used by the accessibility
    /// linearization to read a rendered grid cell by cell.
    public static func cells(in line: String) -> [String] {
        MarkdownTableRow(line).cells
    }

    /// Block precedence: lines the parser assigns to another construct
    /// before table recognition runs. A `# Results | 2024` heading,
    /// `> a | b` quote, `- a | b` list item, or fence delimiter is never a
    /// table row, however many pipes it contains.
    private static func isClaimedByAnotherBlock(_ trimmed: String) -> Bool {
        guard let first = trimmed.first else { return true }
        switch first {
        case "#", ">":
            return true
        case "`", "~":
            return trimmed.prefix(3).allSatisfy { $0 == first } && trimmed.count >= 3
        case "-", "*", "+":
            // A list marker needs a following space; a separator row like
            // `---` or `--- |` has none (and `-|` is a degenerate cell).
            return trimmed.dropFirst().first == " "
        default:
            if first.isNumber {
                let digits = trimmed.prefix { $0.isNumber }
                let rest = trimmed.dropFirst(digits.count)
                if let punctuation = rest.first, punctuation == "." || punctuation == ")" {
                    return rest.dropFirst().first == " "
                }
            }
            return false
        }
    }
}

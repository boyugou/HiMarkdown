import Foundation

/// A concealed source range and the text VoiceOver should speak in its place.
/// Shared between the macOS (`accessibilityAttributedString(for:)`) and iOS
/// (`accessibilityAttributedValue`) per-platform overrides, since computing
/// *what* to substitute has no AppKit/UIKit dependency — only *how* to apply
/// it to an `NSAttributedString` differs per platform.
public struct MarkdownAccessibleSpokenSubstitution: Equatable, Sendable {
    public let range: NSRange
    public let spokenText: String

    public init(range: NSRange, spokenText: String) {
        self.range = range
        self.spokenText = spokenText
    }
}

/// Computes VoiceOver substitutions for concealed non-prose constructs —
/// images, inline math, footnotes, fenced code blocks, math blocks, and pipe tables —
/// that would otherwise be read as raw Markdown syntax (an image's full
/// `![alt](url)` including a `data:` URL's base64 token; a `$…$`/`$$…$$`
/// delimiter pair around raw LaTeX; a fenced code block's ` ``` ` delimiters
/// and language tag; a table's `| pipe |` grid). A rendered table is a single
/// rasterized image over concealed pipe source, so VoiceOver would otherwise
/// read the pipes and dashes character by character; it is linearized instead
/// into a header-paired row-by-row reading (see `tableSubstitution`).
public enum MarkdownAccessibleSpokenText {
    /// Localized label text a caller supplies (each platform owns its own
    /// `.lproj` catalog, so labels are passed in rather than looked up here).
    public struct Labels: Sendable {
        /// Spoken for an image whose alt text is empty. `nil` skips
        /// substitution for that one image (its raw source is left as-is).
        public let emptyImagePlaceholder: String?
        /// Spoken standalone before a fenced code block with no language tag.
        public let codeBlock: String
        /// Format string with one `%@` for the language name, spoken before a
        /// fenced code block that has one (e.g. "%@ code block").
        public let languageCodeBlockFormat: String
        /// Spoken in place of a Mermaid diagram's raw source (the diagram
        /// description language has no useful linear reading, like the
        /// base64-URL case).
        public let mermaidDiagramPlaceholder: String
        /// Spoken standalone before a `$$…$$` math block's LaTeX.
        public let mathFormula: String
        /// Format string spoken once at the start of a table, with a `%1$d`
        /// row count (data rows, header excluded) and a `%2$d` column count
        /// (e.g. "Table, %1$d rows, %2$d columns"). Not pluralized — spoken
        /// text tolerates "1 rows" and avoiding per-language plural tables
        /// keeps the string set flat.
        public let tableSummaryFormat: String
        /// Format string with one `%d` for the 1-based data-row number, spoken
        /// before each row's cells (e.g. "Row %d").
        public let tableRowFormat: String
        /// Spoken in place of a table cell whose text is empty, so a blank cell
        /// is not silently skipped (which would misalign the header pairing).
        public let tableEmptyCell: String
        /// Format string with one `%d` for the number of a footnote, spoken for
        /// a reference to it and before the note itself (e.g. "footnote %d").
        public let footnoteFormat: String

        public init(
            emptyImagePlaceholder: String?,
            codeBlock: String,
            languageCodeBlockFormat: String,
            mermaidDiagramPlaceholder: String,
            mathFormula: String,
            tableSummaryFormat: String,
            tableRowFormat: String,
            tableEmptyCell: String,
            footnoteFormat: String
        ) {
            self.emptyImagePlaceholder = emptyImagePlaceholder
            self.codeBlock = codeBlock
            self.languageCodeBlockFormat = languageCodeBlockFormat
            self.mermaidDiagramPlaceholder = mermaidDiagramPlaceholder
            self.mathFormula = mathFormula
            self.tableSummaryFormat = tableSummaryFormat
            self.tableRowFormat = tableRowFormat
            self.tableEmptyCell = tableEmptyCell
            self.footnoteFormat = footnoteFormat
        }
    }

    /// Substitutions for every construct whose full source range is
    /// CONTAINED in `range` (not just overlapping) — a request that partially
    /// overlaps a construct (e.g. stepping character-by-character to a
    /// position deep inside a multi-line code block) is left for the caller
    /// to pass through unmodified, since a partial-overlap substitution has
    /// no well-defined semantics and risks corrupting VoiceOver's own
    /// position tracking (a substitution changes the range's rendered
    /// length).
    ///
    /// `missingPicture` gives the words for an image in a range when the page
    /// says there why it cannot show it.
    public static func substitutions(
        in document: ParsedMarkdown,
        source: NSString,
        containedIn range: NSRange,
        labels: Labels,
        missingPicture: (NSRange) -> String? = { _ in nil }
    ) -> [MarkdownAccessibleSpokenSubstitution] {
        var results: [MarkdownAccessibleSpokenSubstitution] = []

        // A whole table is substituted as one linearized reading; an image or
        // inline-math span sitting inside a table cell (the parser does emit
        // inline spans within table rows) is therefore skipped so its inner
        // substitution cannot overlap the enclosing table's — overlapping
        // substitutions would corrupt the back-to-front range replacement the
        // callers apply.
        let tables = tableGroups(in: document.blocks, source: source)
        func insideATable(_ span: NSRange) -> Bool {
            tables.contains { NSLocationInRange(span.location, $0.range) }
        }

        lazy var footnotes = MarkdownFootnoteNumbers(document)

        for span in document.spans {
            guard isContained(span.sourceRange, in: range), !insideATable(span.sourceRange) else { continue }
            switch span.kind {
            case let .image(altText, _, _):
                let spoken = missingPicture(span.sourceRange) ?? (altText.isEmpty
                    ? labels.emptyImagePlaceholder
                    : MarkdownInlineText.visible(in: altText))
                guard let spoken else { continue }
                results.append(MarkdownAccessibleSpokenSubstitution(range: span.sourceRange, spokenText: spoken))
            case .inlineMath:
                guard isValid(span.contentRange, in: source) else { continue }
                results.append(MarkdownAccessibleSpokenSubstitution(
                    range: span.sourceRange,
                    spokenText: source.substring(with: span.contentRange)
                ))
            case .footnoteReference(let label):
                guard let number = footnotes[label] else { continue }
                results.append(MarkdownAccessibleSpokenSubstitution(
                    range: span.sourceRange,
                    spokenText: ", " + String(format: labels.footnoteFormat, number)
                ))
            default:
                continue
            }
        }

        for block in document.blocks {
            guard isContained(block.sourceRange, in: range), isValid(block.contentRange, in: source) else { continue }
            switch block.kind {
            case let .fencedCodeBlock(language):
                let code = source.substring(with: block.contentRange)
                let trimmedLanguage = language?.trimmingCharacters(in: .whitespacesAndNewlines)
                let spoken: String
                if trimmedLanguage?.lowercased() == "mermaid" {
                    spoken = labels.mermaidDiagramPlaceholder
                } else if let trimmedLanguage, !trimmedLanguage.isEmpty {
                    spoken = String(format: labels.languageCodeBlockFormat, trimmedLanguage) + ": " + code
                } else {
                    spoken = labels.codeBlock + ": " + code
                }
                results.append(MarkdownAccessibleSpokenSubstitution(range: block.sourceRange, spokenText: spoken))
            case .mathBlock:
                let latex = source.substring(with: block.contentRange)
                results.append(MarkdownAccessibleSpokenSubstitution(
                    range: block.sourceRange,
                    spokenText: labels.mathFormula + ": " + latex
                ))
            case .footnoteDefinition:
                guard let marker = block.markupRange, let number = footnotes.number(of: block, in: source) else {
                    continue
                }
                results.append(MarkdownAccessibleSpokenSubstitution(
                    range: marker,
                    spokenText: String(format: labels.footnoteFormat, number) + ":"
                ))
            default:
                continue
            }
        }

        for group in tables {
            guard isContained(group.range, in: range), isValid(group.range, in: source) else { continue }
            if let substitution = tableSubstitution(for: group, source: source, labels: labels) {
                results.append(substitution)
            }
        }

        return results
    }

    /// A run of consecutive table-row blocks that forms one grid: an optional
    /// header row, a separator row, then zero or more data rows. `range` spans
    /// the whole grid in the source.
    private struct TableGroup {
        var range: NSRange
        var headerRow: NSRange?
        var dataRows: [NSRange]
    }

    /// Groups the document's table-row blocks into per-table runs. Table rows
    /// arrive here contiguous and source-ordered within `document.blocks` (the
    /// parser emits them as one run), but the block array as a whole is parse
    /// order, so this sorts the table rows by location first, then breaks a new
    /// group whenever the next row cannot continue the current one: a header row
    /// always begins a table; a separator continues only the header directly
    /// above it (else it begins a headerless table); and any row that does not
    /// abut the previous one in the source begins a fresh table (two tables
    /// separated by a blank line).
    private static func tableGroups(in blocks: [MarkdownBlock], source: NSString) -> [TableGroup] {
        let rows = blocks
            .filter { $0.kind == .tableHeaderRow || $0.kind == .tableSeparatorRow || $0.kind == .tableDataRow }
            .sorted { $0.sourceRange.location < $1.sourceRange.location }

        var groups: [TableGroup] = []
        var previousKind: MarkdownBlock.Kind?
        var previousEnd = 0
        for row in rows {
            // Table-row sourceRanges exclude the trailing newline, so two rows
            // on consecutive source lines are separated only by a single line
            // break; anything longer (a blank line) means separate tables.
            let abutsPrevious = previousKind != nil
                && isSingleLineBreak(from: previousEnd, to: row.sourceRange.location, in: source)
            let continuesTable: Bool
            switch row.kind {
            case .tableHeaderRow:
                continuesTable = false
            case .tableSeparatorRow:
                continuesTable = abutsPrevious && previousKind == .tableHeaderRow
            case .tableDataRow:
                continuesTable = abutsPrevious
                    && (previousKind == .tableSeparatorRow || previousKind == .tableDataRow)
            default:
                continuesTable = false
            }

            if continuesTable, !groups.isEmpty {
                groups[groups.count - 1].range = NSUnionRange(groups[groups.count - 1].range, row.sourceRange)
                if row.kind == .tableDataRow {
                    groups[groups.count - 1].dataRows.append(row.sourceRange)
                }
            } else {
                groups.append(TableGroup(
                    range: row.sourceRange,
                    headerRow: row.kind == .tableHeaderRow ? row.sourceRange : nil,
                    dataRows: row.kind == .tableDataRow ? [row.sourceRange] : []
                ))
            }

            previousKind = row.kind
            previousEnd = NSMaxRange(row.sourceRange)
        }
        return groups
    }

    /// Linearizes one table into a spoken reading. The header row's cells label
    /// each data cell ("column: value"), matching how VoiceOver announces a
    /// cell's column header before its value; a headerless table drops the
    /// pairing and reads bare cells. A leading summary states the grid's
    /// dimensions, the way VoiceOver announces a table's size on entry.
    private static func tableSubstitution(
        for group: TableGroup,
        source: NSString,
        labels: Labels
    ) -> MarkdownAccessibleSpokenSubstitution? {
        func cells(_ range: NSRange?) -> [String] {
            guard let range, isValid(range, in: source) else { return [] }
            return MarkdownTableLineClassifier.cells(in: source.substring(with: range))
        }

        let headers = cells(group.headerRow)
        let rows = group.dataRows.map { cells($0) }
        guard !rows.isEmpty else { return nil }

        let columnCount = max(headers.count, rows.map(\.count).max() ?? 0)
        guard columnCount > 0 else { return nil }

        let parser = MarkdownParser()
        func spoken(_ cell: String) -> String {
            cell.isEmpty
                ? labels.tableEmptyCell
                : parser.textWithInlineHTMLBreaks(MarkdownTableRow.displayText(forSourceCell: cell))
        }
        let headerLabels = headers.map { $0.isEmpty ? "" : spoken($0) }

        var parts: [String] = [String(format: labels.tableSummaryFormat, rows.count, columnCount)]
        for (rowIndex, row) in rows.enumerated() {
            var cellParts: [String] = []
            for column in 0..<columnCount {
                let value = column < row.count ? spoken(row[column]) : labels.tableEmptyCell
                if column < headerLabels.count, !headerLabels[column].isEmpty {
                    cellParts.append("\(headerLabels[column]): \(value)")
                } else {
                    cellParts.append(value)
                }
            }
            parts.append(String(format: labels.tableRowFormat, rowIndex + 1) + ": " + cellParts.joined(separator: ", "))
        }

        return MarkdownAccessibleSpokenSubstitution(
            range: group.range,
            spokenText: parts.joined(separator: ". ")
        )
    }

    /// Whether the source between `start` and `end` is exactly one line break
    /// (`\n` or `\r\n`) — i.e. the two ranges sit on consecutive source lines
    /// with no blank line between them.
    private static func isSingleLineBreak(from start: Int, to end: Int, in source: NSString) -> Bool {
        guard end > start, end <= source.length else { return false }
        let gap = source.substring(with: NSRange(location: start, length: end - start))
        return gap == "\n" || gap == "\r\n" || gap == "\r"
    }

    private static func isContained(_ inner: NSRange, in outer: NSRange) -> Bool {
        inner.location != NSNotFound
            && inner.length > 0
            && NSLocationInRange(inner.location, outer)
            && NSMaxRange(inner) <= NSMaxRange(outer)
    }

    private static func isValid(_ range: NSRange, in source: NSString) -> Bool {
        range.location != NSNotFound && NSMaxRange(range) <= source.length
    }
}

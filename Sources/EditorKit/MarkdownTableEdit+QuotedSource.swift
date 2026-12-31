import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownTableEditor {
    /// Run an existing table command on the bodies of the quoted rows, then
    /// translate the edit and its selection back into the document. The caller
    /// supplies the range of the rendered table, including its quote prefixes.
    static func editQuotedTable(
        text: String,
        tableRange: NSRange,
        caret: Int,
        using makeEdit: (String, NSRange) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        guard let projection = QuotedTableSource(text: text, range: tableRange),
              let plainCaret = projection.projectedOffset(at: caret),
              let edit = makeEdit(projection.markdown, NSRange(location: plainCaret, length: 0)) else { return nil }
        return projection.translate(edit)
    }

    internal static func quotedSourceCellRange(
        text: String, tableRange: NSRange, carrier: Int, row: Int, column: Int
    ) -> NSRange? {
        guard let projection = QuotedTableSource(text: text, range: tableRange),
              let offset = projection.projectedOffset(at: carrier),
              let range = sourceCellRange(text: projection.markdown, containing: offset, row: row, column: column)
        else { return nil }
        return projection.originalCellRange(range)
    }

    static func quotedTableDisplayCell(text: String, tableRange: NSRange, caret: Int) -> (row: Int, column: Int)? {
        guard let projection = QuotedTableSource(text: text, range: tableRange),
              let offset = projection.projectedOffset(at: caret),
              let table = parseTableBlock(text: projection.markdown, cursorLocation: offset, allowHeaderless: true),
              table.rowIndex != 1 else { return nil }
        let row = table.rowIndex == 0 ? 0 : table.rowIndex - (table.isHeaderless ? 2 : 1)
        return (row, table.columnIndex)
    }

    /// Source navigation should count cells without including the ">" of
    /// each row. Move and insertion both use the same original coordinates.
    static func quotedTabNavigation(
        text: String, tableRange: NSRange, caret: Int, isBackward: Bool
    ) -> TabNavigationResult? {
        guard let projection = QuotedTableSource(text: text, range: tableRange),
              let offset = projection.projectedOffset(at: caret),
              let result = tabNavigation(
                  text: projection.markdown, selectedRange: NSRange(location: offset, length: 0),
                  isBackward: isBackward
              ) else { return nil }
        switch result {
        case .moveCursor(let range):
            return .moveCursor(to: projection.originalCellRange(range))
        case .insertEdit(let edit):
            return projection.translate(edit).map(TabNavigationResult.insertEdit)
        }
    }
}

private struct QuotedTableSource {
    private struct Row {
        let body: NSRange
        let offset: Int
        let prefix: String
        let lineEnding: String?
    }

    let markdown: String
    private let rows: [Row]

    init?(text: String, range: NSRange) {
        let source = text as NSString
        guard range.length > 0, MarkdownTableEditor.isValidSelectionRange(range, in: source) else { return nil }
        var rows: [Row] = []
        var parts: [String] = []
        var depth: Int?
        var position = range.location
        var offset = 0
        while position < NSMaxRange(range) {
            let line = source.lineRange(for: NSRange(location: position, length: 0))
            let marker = MarkdownBlockquote.markerRun(atLineStart: position, in: source)
            let start = NSMaxRange(marker.range)
            // The rendered range stops before the last terminator. Include
            // that terminator in the projection so append uses its spelling.
            let end = NSMaxRange(line)
            var contentEnd = position
            source.getLineStart(nil, end: nil, contentsEnd: &contentEnd, for: line)
            guard line.location == position, marker.depth > 0,
                  depth == nil || depth == marker.depth,
                  start < contentEnd, contentEnd <= NSMaxRange(range) else { return nil }
            depth = marker.depth
            let body = NSRange(location: start, length: end - start)
            let raw = source.substring(with: body)
            let lineEnding = raw.last.flatMap { $0.isNewline ? String($0) : nil }
            rows.append(Row(
                body: body,
                offset: offset,
                prefix: source.substring(with: marker.range),
                lineEnding: lineEnding
            ))
            parts.append(raw)
            offset += body.length
            position = end
        }
        self.rows = rows
        self.markdown = parts.joined()
    }

    func projectedOffset(at original: Int) -> Int? {
        guard let row = rows.last(where: { $0.body.location <= original }),
              original <= NSMaxRange(row.body) else { return nil }
        return row.offset + original - row.body.location
    }

    func originalCellRange(_ range: NSRange) -> NSRange {
        let start = originalOffset(at: range.location)
        return NSRange(location: start, length: range.length)
    }

    func translate(_ edit: MarkdownBlockEdit) -> MarkdownBlockEdit? {
        let editRange = edit.replacementRange
        let sourceLength = markdown.utf16.count
        guard MarkdownSelectionRangeValidator.isValid(editRange, sourceLength: sourceLength),
              MarkdownSelectionRangeValidator.isValid(
                  edit.selectedRangeAfterEdit,
                  sourceLength: sourceLength - editRange.length + edit.replacementString.utf16.count
              ),
              let first = rowIndex(at: editRange.location) else { return nil }
        let start = originalOffset(at: editRange.location)
        var end = originalOffset(at: NSMaxRange(editRange))

        var lines = MarkdownTableModel.splitLinesPreservingEndings(edit.replacementString)
        if edit.replacementString.last?.isNewline == true { lines.append("") }
        var replacement = ""
        var adjustments: [(offset: Int, delta: Int)] = []
        let rowOrigins = edit.tableRowOrigins
        guard rowOrigins == nil || rowOrigins?.count == lines.count else { return nil }
        var sourceRow = first
        var offset = 0
        for (index, line) in lines.enumerated() {
            if let rowOrigins {
                if let origin = rowOrigins[index] {
                    guard rows.indices.contains(origin) else { return nil }
                    sourceRow = origin
                }
            } else {
                sourceRow = min(first + index, rows.count - 1)
            }
            let row = rows[sourceRow]
            if index > 0 {
                replacement += row.prefix
                adjustments.append((offset, row.prefix.utf16.count))
            }
            offset += line.utf16.count
            if rowOrigins != nil, let last = line.last, last.isNewline, let originalEnding = row.lineEnding {
                replacement += line.dropLast() + originalEnding
                adjustments.append((offset, originalEnding.utf16.count - String(last).utf16.count))
            } else {
                replacement += line
            }
        }
        if rowOrigins != nil, let terminalEnding = rows.last?.lineEnding,
           NSMaxRange(editRange) == sourceLength - terminalEnding.utf16.count {
            end += terminalEnding.utf16.count
            replacement += rows[sourceRow].lineEnding ?? terminalEnding
        }
        let originalRange = NSRange(location: start, length: end - start)

        func translateSelectionOffset(_ position: Int) -> Int {
            let local = position - editRange.location
            if local < 0 { return originalOffset(at: position) }
            if local > offset {
                return originalOffset(at: position - offset + editRange.length)
                    + replacement.utf16.count - originalRange.length
            }
            return start + local + adjustments.lazy.prefix(while: { $0.offset <= local }).reduce(0) { $0 + $1.delta }
        }
        let selectionStart = translateSelectionOffset(edit.selectedRangeAfterEdit.location)
        let selectionEnd = translateSelectionOffset(NSMaxRange(edit.selectedRangeAfterEdit))
        return MarkdownBlockEdit(
            replacementRange: originalRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: selectionStart, length: selectionEnd - selectionStart)
        )
    }

    private func rowIndex(at offset: Int) -> Int? {
        rows.lastIndex(where: { $0.offset <= offset })
    }

    private func originalOffset(at offset: Int) -> Int {
        let row = rows[rowIndex(at: offset) ?? 0]
        return row.body.location + offset - row.offset
    }
}

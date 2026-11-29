import Foundation
import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    struct TableRun {
        let carrier: MarkdownBlock
        let rows: [MarkdownBlock]
        let allowHeaderless: Bool
    }

    func tableRuns(in blocks: [MarkdownBlock]) -> [TableRun] {
        let rows = sourceOrderedTableRows(in: blocks)
        var runs: [TableRun] = []
        var index = 0

        while index < rows.count {
            let row = rows[index]

            if row.kind == .tableHeaderRow,
               index + 1 < rows.count,
               rows[index + 1].kind == .tableSeparatorRow,
               rowsAreAdjacent(row, rows[index + 1]) {
                let start = index
                index += 2
                while index < rows.count,
                      rows[index].kind == .tableDataRow,
                      rowsAreAdjacent(rows[index - 1], rows[index]) {
                    index += 1
                }
                runs.append(TableRun(carrier: row, rows: Array(rows[start..<index]), allowHeaderless: false))
                continue
            }

            if row.kind == .tableSeparatorRow,
               index + 1 < rows.count,
               rows[index + 1].kind == .tableDataRow,
               rowsAreAdjacent(row, rows[index + 1]) {
                let start = index
                index += 2
                while index < rows.count,
                      rows[index].kind == .tableDataRow,
                      rowsAreAdjacent(rows[index - 1], rows[index]) {
                    index += 1
                }
                runs.append(TableRun(carrier: row, rows: Array(rows[start..<index]), allowHeaderless: true))
                continue
            }

            index += 1
        }

        return runs
    }

    private func sourceOrderedTableRows(in blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        var rows = blocks.filter { isTableRow($0.kind) }
        guard rows.count > 1 else {
            return rows
        }
        for index in rows.indices.dropFirst() {
            if rows[index - 1].sourceRange.location > rows[index].sourceRange.location {
                rows.sort { $0.sourceRange.location < $1.sourceRange.location }
                break
            }
        }
        return rows
    }

    func isTableRow(_ kind: MarkdownBlock.Kind) -> Bool {
        kind.isTableRowKind
    }

    private func rowsAreAdjacent(_ lhs: MarkdownBlock, _ rhs: MarkdownBlock) -> Bool {
        lhs.sourceRange.location + lhs.sourceRange.length <= rhs.sourceRange.location
            && rhs.sourceRange.location - (lhs.sourceRange.location + lhs.sourceRange.length) <= 2
    }
}

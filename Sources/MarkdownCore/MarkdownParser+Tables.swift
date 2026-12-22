import Foundation

extension MarkdownParser {
    /// Detects Markdown pipe table row sequences among the raw line blocks and converts
    /// them to typed table block kinds. Two table shapes are recognized:
    ///
    /// - Standard: a header row immediately followed by a separator row (cells
    ///   of dashes/colons), then zero or more data rows.
    /// - Headerless: a separator row that begins the block (no header line
    ///   above it) followed by at least one data row. This is a lenient
    ///   Markdown extension — the header is treated as empty. It renders as a
    ///   table with a blank header, which is how delimiter-first tables (a
    ///   common shape in generated Markdown) are expected to display. The
    ///   emitted blocks are `.tableSeparatorRow` (first) + `.tableDataRow`s,
    ///   with no synthetic header block; both renderers synthesize the empty
    ///   header at render time.
    func parseTableBlocks(from lines: some Sequence<MarkdownBlock>, source: String) -> [MarkdownBlock] {
        guard source.utf8.contains(UInt8(ascii: "|")) else { return [] }
        let blocks = Array(lines)
        let nsSource = source as NSString
        var tableBlocks: [MarkdownBlock] = []
        var index = 0

        while index < blocks.count {
            let block = blocks[index]

            guard block.kind == .paragraph || block.kind == .blank else {
                index += 1
                continue
            }

            let line = nsSource.substring(with: block.sourceRange)
            let separatorIndex = index + 1

            // Standard table: pipe header row followed by a separator row.
            if MarkdownTableLineClassifier.isTableContinuationLine(line),
               separatorIndex < blocks.count,
               rowsAreAdjacent(block, blocks[separatorIndex], in: nsSource),
               case let separatorLine = nsSource.substring(with: blocks[separatorIndex].sourceRange),
               isSeparatorRow(separatorLine),
               tableCells(line).count == parseColumnAlignments(separatorLine).count {
                let alignments = parseColumnAlignments(separatorLine)
                tableBlocks.append(block.asTableBlock(kind: .tableHeaderRow, columnAlignments: alignments))
                tableBlocks.append(blocks[separatorIndex].asTableBlock(
                    kind: .tableSeparatorRow,
                    columnAlignments: alignments
                ))
                index = appendDataRows(
                    from: blocks,
                    startingAt: separatorIndex + 1,
                    alignments: alignments,
                    nsSource: nsSource,
                    into: &tableBlocks
                )
                continue
            }

            // Headerless table: a separator row directly above a data row.
            if isSeparatorRow(line),
               separatorIndex < blocks.count,
               rowsAreAdjacent(block, blocks[separatorIndex], in: nsSource),
               isContinuationRow(blocks[separatorIndex], nsSource: nsSource),
               !tableCells(nsSource.substring(with: blocks[separatorIndex].sourceRange)).isEmpty {
                let alignments = parseColumnAlignments(line)
                tableBlocks.append(block.asTableBlock(kind: .tableSeparatorRow, columnAlignments: alignments))
                index = appendDataRows(
                    from: blocks,
                    startingAt: separatorIndex,
                    alignments: alignments,
                    nsSource: nsSource,
                    into: &tableBlocks
                )
                continue
            }

            index += 1
        }

        return tableBlocks
    }

    /// Whether `block` is a data row, including an all-empty `|  |  |` row.
    /// A separator establishes the table even when its first data row is empty.
    private func isContinuationRow(_ block: MarkdownBlock, nsSource: NSString) -> Bool {
        guard block.kind == .paragraph || block.kind == .blank else { return false }
        return MarkdownTableLineClassifier.isTableContinuationLine(nsSource.substring(with: block.sourceRange))
    }

    // The raw block list can omit a comment or another absorbed container.
    // Tables span physically adjacent source lines, like the cell model.
    private func rowsAreAdjacent(_ row: MarkdownBlock, _ next: MarkdownBlock, in source: NSString) -> Bool {
        let end = NSMaxRange(row.sourceRange)
        let separatorLength = next.sourceRange.location - end
        guard (1...2).contains(separatorLength) else { return false }
        let first = source.character(at: end)
        if separatorLength == 1 { return first == 0x0A || first == 0x0D }
        return first == 0x0D && source.character(at: end + 1) == 0x0A
    }

    /// Appends contiguous `.tableDataRow` blocks starting at `start`, stopping at
    /// the first non-pipe block, and returns the index just past the last one.
    private func appendDataRows(
        from blocks: [MarkdownBlock],
        startingAt start: Int,
        alignments: [MarkdownColumnAlignment],
        nsSource: NSString,
        into tableBlocks: inout [MarkdownBlock]
    ) -> Int {
        var index = start
        while index < blocks.count, rowsAreAdjacent(blocks[index - 1], blocks[index], in: nsSource),
              isContinuationRow(blocks[index], nsSource: nsSource) {
            tableBlocks.append(blocks[index].asTableBlock(kind: .tableDataRow, columnAlignments: alignments))
            index += 1
        }
        return index
    }

    /// Markdown per-cell rule (`:?-+:?` per cell), matching
    /// `MarkdownTableModel.isSeparatorCells`: the looser any-mix-of-`|-: `
    /// acceptance let `| - - |` and bare-`:` cells form headed tables that
    /// the display model then refused — table styling with no grid and dead
    /// commands.
    private func isSeparatorRow(_ line: String) -> Bool {
        // A separator must first be a valid table line at all (block and
        // indentation precedence included).
        guard MarkdownTableLineClassifier.isTableLine(line) else { return false }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return false }
        let cells = tableCells(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            var body = cell.trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { return false }
            if body.hasPrefix(":") { body.removeFirst() }
            if body.hasSuffix(":") { body.removeLast() }
            return !body.isEmpty && body.allSatisfy { $0 == "-" }
        }
    }

    /// Parses a Markdown pipe table separator row into per-column alignments. Each cell's
    /// leading/trailing colons select alignment: `:---` left, `:---:` center,
    /// `---:` right, `---` none.
    public func parseColumnAlignments(_ separatorLine: String) -> [MarkdownColumnAlignment] {
        tableCells(separatorLine).map { cell in
            let hasLeading = cell.hasPrefix(":")
            let hasTrailing = cell.hasSuffix(":")
            switch (hasLeading, hasTrailing) {
            case (true, true): return .center
            case (true, false): return .left
            case (false, true): return .right
            case (false, false): return .none
            }
        }
    }

    private func tableCells(_ line: String) -> [String] {
        MarkdownTableLineClassifier.cells(in: line)
    }
}

private extension MarkdownBlock {
    func asTableBlock(
        kind: MarkdownBlock.Kind,
        columnAlignments: [MarkdownColumnAlignment]? = nil
    ) -> MarkdownBlock {
        MarkdownBlock(
            kind: kind,
            sourceRange: sourceRange,
            markupRange: markupRange,
            trailingMarkupRange: trailingMarkupRange,
            contentRange: contentRange,
            columnAlignments: columnAlignments
        )
    }
}

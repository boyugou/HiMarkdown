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
    func parseTableBlocks(from blocks: [MarkdownBlock], source: String) -> [MarkdownBlock] {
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
            if isPipeRow(line),
               separatorIndex < blocks.count,
               case let separatorLine = nsSource.substring(with: blocks[separatorIndex].sourceRange),
               isSeparatorRow(separatorLine),
               tableCells(line).count == parseColumnAlignments(separatorLine).count {
                let alignments = parseColumnAlignments(separatorLine)
                tableBlocks.append(block.asTableBlock(kind: .tableHeaderRow, columnAlignments: alignments))
                tableBlocks.append(blocks[separatorIndex].asTableBlock(kind: .tableSeparatorRow, columnAlignments: alignments))
                index = appendDataRows(from: blocks, startingAt: separatorIndex + 1,
                                       alignments: alignments, nsSource: nsSource, into: &tableBlocks)
                continue
            }

            // Headerless table: a separator row directly above a data row.
            if isSeparatorRow(line),
               separatorIndex < blocks.count,
               isDataRow(blocks[separatorIndex], nsSource: nsSource) {
                let alignments = parseColumnAlignments(line)
                tableBlocks.append(block.asTableBlock(kind: .tableSeparatorRow, columnAlignments: alignments))
                index = appendDataRows(from: blocks, startingAt: separatorIndex,
                                       alignments: alignments, nsSource: nsSource, into: &tableBlocks)
                continue
            }

            index += 1
        }

        return tableBlocks
    }

    /// Whether `block` is a content-bearing pipe row eligible to START a table
    /// (used for the headerless `separator`-then-data shape): a paragraph/blank
    /// line whose trimmed cells are not all empty.
    private func isDataRow(_ block: MarkdownBlock, nsSource: NSString) -> Bool {
        guard block.kind == .paragraph || block.kind == .blank else { return false }
        return isPipeRow(nsSource.substring(with: block.sourceRange))
    }

    /// Whether `block` CONTINUES an already-open table: like `isDataRow` but also
    /// admitting an all-empty `|  |  |` row as an empty-cell data row. A
    /// content-free pipe row cannot start or seed a table (above), but once a
    /// header + separator have opened one it is a valid data row — matching how
    /// the editor inserts a blank row, and kept in lockstep with the editing
    /// model's extent scan (`MarkdownTableModel.parseTableBlock`).
    private func isContinuationRow(_ block: MarkdownBlock, nsSource: NSString) -> Bool {
        guard block.kind == .paragraph || block.kind == .blank else { return false }
        return MarkdownTableLineClassifier.isTableContinuationLine(nsSource.substring(with: block.sourceRange))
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
        while index < blocks.count, isContinuationRow(blocks[index], nsSource: nsSource) {
            tableBlocks.append(blocks[index].asTableBlock(kind: .tableDataRow, columnAlignments: alignments))
            index += 1
        }
        return index
    }

    private func isPipeRow(_ line: String) -> Bool {
        // Delegate to the shared classifier: block precedence (a list/
        // quote/heading/fence line is never a table row, pipes
        // notwithstanding), indented-code precedence, the unescaped-pipe
        // rule, and the non-empty-cell rule all live there, pinned against
        // this parser by the parity suite. A private near-copy here let the
        // two drift (`- |--` was claimed as a separator under a header even
        // though the classifier — and the list parser — own that line).
        MarkdownTableLineClassifier.isTableLine(line)
    }

    /// Markdown per-cell rule (`:?-+:?` per cell), matching
    /// `MarkdownTableModel.isSeparatorCells`: the looser any-mix-of-`|-: `
    /// acceptance let `| - - |` and bare-`:` cells form headed tables that
    /// the display model then refused — table styling with no grid and dead
    /// commands.
    private func isSeparatorRow(_ line: String) -> Bool {
        // A separator must first be a valid table line at all (block and
        // indentation precedence included).
        guard isPipeRow(line) else { return false }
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

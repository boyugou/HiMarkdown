import Foundation
import MarkdownCore

/// Projects a selection in the document's original UTF-16 coordinates. The editor
/// supplies its current block/span indexes so copying a short selection only visits
/// the relevant part of a rendered document.
public struct MarkdownClipboardProjection {
    let source: NSString
    let parser: MarkdownParser
    let blocks: [MarkdownBlock]
    private let blockIndex: MarkdownSourceRangeIndex
    private let spans: [MarkdownSpan]
    private let nestedEmphasis: [MarkdownSpan]
    private let multiLineRanges: [NSRange]?
    private let spanIndex: MarkdownSourceRangeIndex

    /// Supply ordered arrays and their indexes from the same render generation.
    public init(
        document: ParsedMarkdown,
        options: MarkdownSyntaxOptions,
        orderedBlocks: [MarkdownBlock]? = nil,
        blockIndex: MarkdownSourceRangeIndex? = nil,
        orderedSpans: [MarkdownSpan]? = nil,
        spanIndex: MarkdownSourceRangeIndex? = nil,
        nestedEmphasis: [MarkdownSpan]? = nil,
        multiLineRanges: [NSRange]? = nil
    ) {
        source = document.source as NSString
        parser = MarkdownParser(syntaxOptions: options)
        blocks = orderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        self.blockIndex = blockIndex ?? MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange))
        spans = orderedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
        self.spanIndex = spanIndex ?? MarkdownSourceRangeIndex(sourceOrderedRanges: spans.map(\.sourceRange))
        self.multiLineRanges = multiLineRanges
        if let nestedEmphasis {
            self.nestedEmphasis = nestedEmphasis
        } else if zip(blocks, blocks.dropFirst()).contains(where: { $0.kind == .paragraph && $1.kind == .paragraph }) {
            let ns = source
            self.nestedEmphasis = parser.nestedEmphasisSpans(document.source, blocks: blocks).filter {
                ns.rangeOfCharacter(from: .newlines, range: $0.sourceRange).location != NSNotFound
            }
        } else {
            self.nestedEmphasis = []
        }
    }

    public func clipboardContent(in selections: [NSRange]) -> (text: String, isTabular: Bool) {
        (text(in: selections), selections.count == 1 && includesOnlyWholeTableRows(selections[0]))
    }

    /// A spreadsheet flavor identifies even a single copied row. Attach it only
    /// when the source selection consists of complete rows from one table.
    private func includesOnlyWholeTableRows(_ selection: NSRange) -> Bool {
        guard selection.length > 0, MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return false }
        var endOfLine = selection.location
        var endOfRow = selection.location
        var hasContent = false
        for block in blocks[blockIndex.candidateIndices(touching: selection)] {
            let row = block.sourceRange
            guard NSIntersectionRange(row, selection).length > 0 else { continue }
            guard block.kind.isTableRowKind, row.location == endOfLine,
                  NSMaxRange(row) <= NSMaxRange(selection) else { return false }
            hasContent = hasContent || block.kind != .tableSeparatorRow
            endOfRow = NSMaxRange(row)
            endOfLine = NSMaxRange(source.lineRange(for: row))
        }
        return hasContent && (NSMaxRange(selection) == endOfRow || NSMaxRange(selection) == endOfLine)
    }

    public func text(in selections: [NSRange]) -> String {
        selections.map { text(in: $0) }.joined(separator: "\n")
    }

    public func text(in selection: NSRange) -> String {
        text(in: selection, nesting: 0)
    }

    func text(in selection: NSRange, nesting: Int) -> String {
        guard selection.length > 0, MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return "" }
        var changes = ClipboardTextChanges()
        var literalRanges: [NSRange] = []
        var quoteEnd = -1
        var tableEnd = -1
        var columns = 0
        for index in blockIndex.candidateIndices(touching: selection) {
            let block = blocks[index]
            let range = NSIntersectionRange(block.sourceRange, selection)
            guard range.length > 0 else { continue }
            switch block.kind {
            case .fencedCodeBlock, .indentedCodeBlock, .mathBlock:
                literalRanges.append(block.sourceRange)
                var body = block.contentRange
                // Copying a line inside a fence includes its selected terminator.
                // When the closing fence is selected too, its separator is markup.
                if case .fencedCodeBlock = block.kind, let closing = block.trailingMarkupRange,
                   NSMaxRange(selection) <= closing.location {
                    body.length = closing.location - body.location
                }
                let content = NSIntersectionRange(body, range)
                changes.replace(range, with: source.substring(with: content))
            case .tableHeaderRow, .tableDataRow:
                literalRanges.append(block.sourceRange)
                if range == block.sourceRange, index >= tableEnd {
                    (columns, tableEnd) = tableDimensions(at: index)
                }
                changes.replace(range, with: tableRowAsPlainText(block, selected: range, columns: columns))
            case .tableSeparatorRow:
                var delimiter = source.lineRange(for: block.sourceRange)
                // A selection ending at the delimiter should end at its header.
                if NSMaxRange(selection) <= NSMaxRange(block.sourceRange), selection.location < delimiter.location {
                    let previous = source.lineRange(for: NSRange(location: delimiter.location - 1, length: 0))
                    var end = 0
                    source.getLineStart(nil, end: nil, contentsEnd: &end, for: previous)
                    delimiter = NSUnionRange(delimiter, NSRange(location: end, length: delimiter.location - end))
                }
                changes.remove(delimiter)
            case .thematicBreak:
                changes.remove(block.sourceRange)
            case .quote:
                guard index >= quoteEnd else { continue }
                let run = quotedRun(containing: index)
                quoteEnd = run.upperBound
                let extent = NSUnionRange(blocks[run.lowerBound].sourceRange, blocks[run.upperBound - 1].sourceRange)
                literalRanges.append(extent)
                let part = NSIntersectionRange(selection, extent)
                changes.replace(part, with: quotedText(in: run, selection: part, nesting: nesting))
            case .heading, .orderedListItem, .unorderedListItem, .taskListItem:
                changes.retainContent(of: block.sourceRange, content: block.contentRange)
            default:
                break
            }
        }
        let literals = MarkdownRangeOverlapIndex(literalRanges)
        for span in spans[spanIndex.candidateIndices(touching: selection)]
            where NSIntersectionRange(span.sourceRange, selection).length > 0 && !literals
            .intersects(span.sourceRange) {
            appendInline(span, in: source, offset: 0, selection: selection, changes: &changes)
        }
        // The renderer applies emphasis across soft line breaks in its nested-span pass.
        let wrapped = multiLineRanges.map { ranges in
            Set(ranges.filter { NSIntersectionRange($0, selection).length > 0 })
        }
        if wrapped?.isEmpty != true {
            for span in nestedEmphasis where (wrapped?.contains(span.sourceRange) ?? true)
                && NSIntersectionRange(span.sourceRange, selection).length > 0 && !literals
                .intersects(span.sourceRange) {
                changes.retainContent(of: span.sourceRange, content: span.contentRange)
            }
        }
        let result = changes.text(in: selection, source: source)
        // Clipboard selections historically use their dominant line ending.
        // Most source already has a single convention; these need no conversion.
        guard result.utf8.contains(13), LineEnding.detect(in: result) == .mixed else { return result }
        let original = source.substring(with: selection)
        var counts: [Character: Int] = [:]
        var preferred: Character = "\n"
        for character in original where character == "\n" || character == "\r" || character == "\r\n" {
            counts[character, default: 0] += 1
            if counts[character, default: 0] > counts[preferred, default: 0] { preferred = character }
        }
        let ending: LineEnding = preferred == "\r\n" ? .crlf : (preferred == "\r" ? .cr : .lf)
        return ending.normalizedTextForSaving(result)
    }
}

/// Source-relative changes are collected in any order. Assembly copies unchanged
/// runs once and clips hidden markup to the selected portion of the document.
struct ClipboardTextChanges {
    private var edits: [(NSRange, String)] = []

    mutating func replace(_ range: NSRange, with text: String) {
        if range.length > 0 { edits.append((range, text)) }
    }

    mutating func remove(_ range: NSRange) { replace(range, with: "") }

    mutating func retainContent(of range: NSRange, content: NSRange) {
        remove(NSRange(location: range.location, length: content.location - range.location))
        remove(NSRange(location: NSMaxRange(content), length: NSMaxRange(range) - NSMaxRange(content)))
    }

    func text(in selection: NSRange, source: NSString) -> String {
        guard !edits.isEmpty else { return source.substring(with: selection) }
        var cursor = selection.location
        var result = ""
        for (range, value) in edits.sorted(by: {
            $0.0.location == $1.0.location ? $0.0.length > $1.0.length : $0.0.location < $1.0.location
        }) {
            let part = NSIntersectionRange(range, selection)
            guard part.length > 0, NSMaxRange(part) > cursor else { continue }
            if part.location > cursor {
                result += source.substring(with: NSRange(location: cursor, length: part.location - cursor))
            }
            if part == range || value.isEmpty { result += value }
            else { result += source.substring(with: part) }
            cursor = NSMaxRange(part)
        }
        result += source.substring(with: NSRange(location: cursor, length: NSMaxRange(selection) - cursor))
        return result
    }
}

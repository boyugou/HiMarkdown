import Foundation
import MarkdownCore
import MarkdownRender

/// Consecutive source lines that make up one block inside a list item.
private struct ListItemLines {
    enum Kind {
        case quote
        case table
        case code
        /// Lines that only the item's indentation hides from the parser, such as a heading.
        case nested
    }

    let kind: Kind
    /// The entry that holds the block.
    let target: Int
    let followsBlank: Bool
    var lines: [String] = []
    /// Blank lines that belong to the block only when another line of it follows.
    var blanks = 0
}

extension MarkdownHTMLExporter.Renderer {
    /// Renders a list run starting at `blocks[index]` and returns the resulting
    /// HTML plus the index past the run. Absorbs paragraph continuations, code
    /// blocks, blockquotes, headings, and pipe tables that are indented under the
    /// open item, so a list item's child blocks render inside its `<li>` rather
    /// than as siblings.
    func renderListRun(blocks: [MarkdownBlock], from index: Int) -> (html: String, runEnd: Int) {
        let runEnd = MarkdownHTMLExporter.collectListRun(blocks: blocks, from: index, in: nsSource)
        var listDepths = MarkdownListIndent.DepthResolver(source: nsSource)
        var entries: [MarkdownHTMLExporter.ListEntry] = []
        var pendingBlank = false
        var pending: ListItemLines?
        // The entry whose text or paragraph the previous line belongs to.
        var openParagraph: Int?
        // Where the text of the last item starts. A code block can stand there.
        var itemTextStart = NSNotFound

        // The deepest open entry whose content-column is ≤ `indent`. A later
        // entry at the same depth or above has closed an entry: text three
        // columns in, below `10. b`, does not belong to `9. a`. Falls back to
        // the most recent entry when no match exists.
        func entryIndexFor(indent: Int) -> Int {
            var openDepth = Int.max
            for i in stride(from: entries.count - 1, through: 0, by: -1) where entries[i].depth < openDepth {
                if entries[i].contentIndent <= indent { return i }
                openDepth = entries[i].depth
            }
            return entries.count - 1
        }
        func attach(_ html: String, isParagraph: Bool = false, to target: Int, followsBlank: Bool) {
            guard entries.indices.contains(target) else { return }
            // Below a sublist, the block goes after it.
            let isBelowSublist = entries[(target + 1)...].contains { $0.depth > entries[target].depth }
            let continuation = MarkdownHTMLExporter.ListEntry.Continuation(html: html, isParagraph: isParagraph)
            if isBelowSublist {
                entries[target].postChildrenContinuations.append(continuation)
            } else {
                entries[target].bodyContinuations.append(continuation)
            }
            if followsBlank { entries[target].separatesBlocks = true }
        }
        func flush() {
            guard let block = pending else { return }
            pending = nil
            let text = block.lines.joined(separator: "\n")
            let html = switch block.kind {
            case .quote: "<blockquote>\(renderNestedBlocks(text))</blockquote>"
            case .table, .nested: renderNestedBlocks(text)
            case .code: "<pre spellcheck=\"false\"><code>\(escapeHTML(text))</code></pre>"
            }
            attach(html, to: block.target, followsBlank: block.followsBlank)
        }
        func add(_ line: String, to kind: ListItemLines.Kind, target: Int) {
            if pending?.kind != kind || pending?.target != target { flush() }
            var block = pending ?? ListItemLines(kind: kind, target: target, followsBlank: pendingBlank)
            block.lines += Array(repeating: "", count: block.blanks) + [line]
            block.blanks = 0
            pending = block
        }
        func text(_ range: NSRange, withoutColumns columns: Int) -> String {
            let removed = MarkdownListMarkerGeometry.leadingLength(in: nsSource, line: range, column: columns)
            return safeSubstring(NSRange(location: range.location + removed, length: range.length - removed))
        }

        for block in blocks[index..<runEnd] {
            if case .blank = block.kind {
                if pending?.kind == .code { pending?.blanks += 1 } else { flush() }
                pendingBlank = true
                openParagraph = nil
                continue
            }
            if let marker = MarkdownHTMLExporter.listMarker(for: block, in: nsSource) {
                flush()
                let heading = block.headingOfListItem(in: nsSource)
                let contentColumn = MarkdownListMarkerGeometry(in: nsSource, line: block.sourceRange)?.contentColumn
                    ?? (block.markupRange?.length ?? 0)
                entries.append(MarkdownHTMLExporter.ListEntry(
                    depth: listDepths.depth(of: block.markupRange),
                    marker: marker,
                    contentHTML: heading == nil ? renderInline(in: block.contentRange) : "",
                    orderedStart: MarkdownHTMLExporter.orderedStart(forMarkup: block.markupRange, in: nsSource),
                    startsAtRight: nestingDepth == 0 && MarkdownWritingDirection.ofFirstLetter(
                        in: nsSource, range: block.contentRange
                    ) == .rightToLeft,
                    precededByBlank: pendingBlank,
                    contentIndent: contentColumn
                ))
                pendingBlank = false
                openParagraph = heading == nil ? entries.count - 1 : nil
                itemTextStart = block.contentRange.location
                if let heading { attach(headingHTML(heading), to: entries.count - 1, followsBlank: false) }
                continue
            }
            guard !entries.isEmpty else { continue }

            let indent = MarkdownHTMLExporter.lineIndent(of: block, in: nsSource)
            let target = entryIndexFor(indent: indent)
            let continuesParagraph = openParagraph == target
            openParagraph = nil
            func attachBlock(_ html: String, to entry: Int) {
                flush()
                attach(html, to: entry, followsBlank: pendingBlank)
            }
            // A quote or a heading that belongs to the item, but is indented by four or more
            // columns. The parser classifies such a line as code or as text.
            func addNestedLine() {
                let columns = entries[target].contentIndent
                add(text(block.sourceRange, withoutColumns: columns), to: .nested, target: target)
            }
            switch block.kind {
            case .quote:
                add(safeSubstring(block.contentRange), to: .quote, target: target)
            case .tableHeaderRow:
                flush()
                add(text(block.sourceRange, withoutColumns: indent), to: .table, target: target)
            case .tableSeparatorRow, .tableDataRow:
                add(text(block.sourceRange, withoutColumns: indent), to: .table, target: target)
            case .paragraph where indent >= 4 && opensBlock(block):
                addNestedLine()
            case .paragraph:
                flush()
                let inline = renderInline(in: trimmingLeadingWhitespace(block.contentRange))
                // A line with no blank before it goes on with the text above it: the item's own
                // text, or a paragraph below that. It starts no new `<p>`.
                if continuesParagraph {
                    entries[target].continueParagraph(with: inline)
                } else {
                    attach(inline, isParagraph: true, to: target, followsBlank: pendingBlank)
                }
                openParagraph = target
            case .indentedCodeBlock:
                if indent < entries[target].contentIndent + 4 {
                    addNestedLine()
                } else {
                    add(safeSubstring(block.contentRange), to: .code, target: target)
                }
            case .fencedCodeBlock(let language):
                attachBlock(
                    fencedCodeHTML(block, language: language),
                    to: block.sourceRange.location == itemTextStart ? entries.count - 1 : target
                )
            case .heading:
                attachBlock(headingHTML(block), to: target)
            case .thematicBreak:
                attachBlock("<hr>", to: target)
            case .mathBlock:
                attachBlock(displayMathBlockHTML(
                    stripCommonLeadingIndent(safeSubstring(block.contentRange)),
                    location: block.sourceRange.location
                ), to: target)
            case .alert(let kind):
                attachBlock(
                    "<blockquote class=\"alert alert-\(kind.rawValue)\">\(renderAlertBody(block: block))</blockquote>",
                    to: target
                )
            default:
                // Nothing to show, such as a comment.
                flush()
                continue
            }
            pendingBlank = false
        }
        flush()
        return (MarkdownHTMLExporter.renderNestedList(entries), runEnd)
    }

    private func headingHTML(_ heading: MarkdownBlock) -> String {
        guard case .heading(let level) = heading.kind else { return "" }
        return "<h\(level)>\(renderInline(in: heading.contentRange))</h\(level)>"
    }

    private func opensBlock(_ line: MarkdownBlock) -> Bool {
        let text = safeSubstring(trimmingLeadingWhitespace(line.sourceRange))
        guard text.hasPrefix(">") || text.hasPrefix("#") else { return false }
        return MarkdownParser(syntaxOptions: syntaxOptions).parse(text).blocks.first?.kind != .paragraph
    }
}

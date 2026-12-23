import Foundation

extension MarkdownDOCXExporter.DocumentBuilder {
    // MARK: - Lists

    /// Collects the contiguous list run starting at `from` into list paragraphs
    /// and returns the XML plus the index just past the run. Each item becomes a
    /// `w:p` with `w:numPr` (shared bullets or an ordered instance) at the
    /// nesting `w:ilvl` derived from its indent. Task items prefix a checkbox
    /// glyph; paragraph continuations indented under an item are emitted as plain
    /// body paragraphs that visually belong to the item.
    func listRun(from start: Int) -> (String, Int) {
        var output = ""
        var listDepths = MarkdownListIndent.DepthResolver(source: nsSource)
        var index = start
        var instances: [Int: (delimiter: unichar, id: Int)] = [:]
        while index < blocks.count {
            let block = blocks[index]
            switch block.kind {
            case .unorderedListItem, .taskListItem(_, isOrdered: false):
                let depth = listDepths.depth(of: block.markupRange)
                for key in instances.keys where key >= depth { instances[key] = nil }
                output += listItemParagraph(block, numID: 1, depth: depth)
                index += 1
            case .orderedListItem, .taskListItem(_, isOrdered: true):
                let depth = listDepths.depth(of: block.markupRange)
                for key in instances.keys where key > depth { instances[key] = nil }
                let marker = MarkdownListMarkerGeometry(in: nsSource, line: block.sourceRange)
                let delimiter = marker?.delimiter ?? 0x2E
                let start = marker?.numberRange.flatMap { Int(substring($0)) } ?? 1
                let numID: Int
                if let instance = instances[depth], instance.delimiter == delimiter {
                    numID = instance.id
                } else {
                    numID = beginOrderedListInstance(start: start, depth: depth, delimiter: delimiter)
                    instances[depth] = (delimiter, numID)
                }
                output += listItemParagraph(block, numID: numID, depth: depth)
                index += 1
            case .blank:
                // A blank only stays inside the run when a further list item
                // follows; otherwise it ends the run for the outer loop.
                var lookahead = index + 1
                while lookahead < blocks.count, blocks[lookahead].kind == .blank { lookahead += 1 }
                guard lookahead < blocks.count, isListBlock(blocks[lookahead]) else { return (output, index) }
                index = lookahead
            case .paragraph where leadingWhitespace(of: block.contentRange) >= 2:
                // Indented continuation paragraph of the open item.
                output += listContinuationParagraph(block)
                index += 1
            default:
                return (output, index)
            }
        }
        return (output, index)
    }

    private func isListBlock(_ block: MarkdownBlock) -> Bool {
        switch block.kind {
        case .unorderedListItem, .orderedListItem, .taskListItem: return true
        case .paragraph: return leadingWhitespace(of: block.contentRange) >= 2
        default: return false
        }
    }

    private func listItemParagraph(_ block: MarkdownBlock, numID: Int, depth: Int) -> String {
        // The abstractNum defines levels 0-8; a deeper indent must clamp to 8 or
        // w:ilvl references a w:lvl that does not exist (invalid OOXML).
        let level = min(depth, 8)
        var prefix = ""
        if case .taskListItem(let isCompleted, _) = block.kind {
            prefix = MarkdownDOCXExporter.run(isCompleted ? "\u{2611} " : "\u{2610} ", style: RunStyle())
        }
        let heading = block.headingOfListItem(in: nsSource)
        var style = ""
        if case .heading(let level)? = heading?.kind { style = "<w:pStyle w:val=\"Heading\(level)\"/>" }
        let runs = renderInlineRuns(in: heading?.contentRange ?? block.contentRange)
        return "<w:p><w:pPr>\(style)<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(numID)\"/></w:numPr></w:pPr>\(prefix)\(runs)</w:p>"
    }

    private func listContinuationParagraph(_ block: MarkdownBlock) -> String {
        let level = listDepth(forMarkup: block.contentRange)
        let indent = 720 + level * 360
        let runs = renderInlineRuns(in: block.contentRange)
        return "<w:p><w:pPr><w:ind w:left=\"\(indent)\"/></w:pPr>\(runs)</w:p>"
    }

    private func listDepth(forMarkup range: NSRange?) -> Int {
        MarkdownListIndent.depth(of: range, in: nsSource)
    }

    private func leadingWhitespace(of range: NSRange) -> Int {
        MarkdownListIndent.leadingWhitespaceColumns(of: range, in: nsSource)
    }

    // MARK: - Code

    func fencedCodeParagraphs(_ block: MarkdownBlock, language: String?) -> String {
        let body = block.fencedCodeText(in: nsSource)
        if language?.lowercased() == "mermaid" {
            return mermaidParagraphs(body)
        }
        return codeLineParagraphs(body)
    }

    /// Renders code text as a run of `CodeBlock`-styled paragraphs, one per line,
    /// so the shaded monospace block reads as it does in the source. Tabs become
    /// `w:tab`; a trailing empty final line is dropped.
    func codeLineParagraphs(_ text: String) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        if lines.isEmpty { lines = [""] }
        var output = ""
        for line in lines {
            output += "<w:p><w:pPr><w:pStyle w:val=\"CodeBlock\"/></w:pPr>\(codeRun(line))</w:p>"
        }
        return output
    }

    private func codeRun(_ line: String) -> String {
        var runs = ""
        for segment in line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init).enumerated() {
            if segment
                .offset >
                0 {
                runs +=
                    "<w:r><w:rPr><w:rFonts w:ascii=\"Consolas\" w:hAnsi=\"Consolas\" w:cs=\"Consolas\"/></w:rPr><w:tab/></w:r>"
            }
            runs += MarkdownDOCXExporter.run(segment.element, style: codeStyle)
        }
        return runs
    }

    private var codeStyle: RunStyle {
        var style = RunStyle()
        style.code = true
        return style
    }

    // MARK: - Math and Mermaid (degraded)

    /// Block math has no Word equivalent here; emit the LaTeX source as a
    /// `CodeBlock` so the equation text is preserved rather than dropped.
    func mathBlockParagraphs(_ body: String) -> String {
        captionLabel("Equation") + codeLineParagraphs(body)
    }

    /// Mermaid diagrams cannot render in Word; emit the diagram source as code
    /// under a caption so the document still carries the definition.
    func mermaidParagraphs(_ body: String) -> String {
        captionLabel("Diagram (Mermaid)") + codeLineParagraphs(body)
    }

    private func captionLabel(_ text: String) -> String {
        "<w:p><w:pPr><w:pStyle w:val=\"Caption\"/></w:pPr>\(MarkdownDOCXExporter.run(text, style: captionStyle))</w:p>"
    }

    private var captionStyle: RunStyle {
        var style = RunStyle()
        style.italic = true
        return style
    }

    // MARK: - Quote

    /// The lines of a quote or of the body of a callout.
    func quoteParagraphs(_ lines: [MarkdownBlock]) -> String {
        let fences = MarkdownQuotedCodeFence.closedFences(in: lines, rows: lines.indices, source: nsSource)
        let fenceRows = Set(fences.flatMap { [$0.openingRow, $0.closingRow] })
        let fencedRows = Set(fences.flatMap { $0.openingRow...$0.closingRow })
        let indentedRows = Set(
            MarkdownQuotedIndentedCode.runs(in: lines, rows: lines.indices, source: nsSource).flatMap(\.self)
        )
        var paragraphs: [String] = []
        for (row, line) in lines.enumerated() where !fenceRows.contains(row) {
            if indentedRows.contains(row) {
                paragraphs.append(codeRun(quotedCode(in: line, withoutColumns: 4)))
            } else if fencedRows.contains(row) {
                paragraphs.append(codeRun(quotedCode(in: line, withoutColumns: 0)))
            } else {
                let text = stripQuoteMarker(substring(line.contentRange)).trimmingCharacters(in: .newlines)
                let isEmpty = text.allSatisfy(\.isWhitespace)
                paragraphs.append(isEmpty ? "" : renderInlineString(text, style: RunStyle(), depth: 0))
            }
        }
        while paragraphs.first == "" { paragraphs.removeFirst() }
        while paragraphs.last == "" { paragraphs.removeLast() }
        if paragraphs.isEmpty { paragraphs = [""] }
        return paragraphs.map { "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/></w:pPr>\($0)</w:p>" }.joined()
    }

    private func quotedCode(in line: MarkdownBlock, withoutColumns columns: Int) -> String {
        guard let text = MarkdownQuotedCodeFence.innerRange(of: line, source: nsSource) else { return "" }
        let indentation = MarkdownListMarkerGeometry.leadingLength(in: nsSource, line: text, column: columns)
        return substring(NSRange(location: text.location + indentation, length: text.length - indentation))
            .trimmingCharacters(in: .newlines)
    }

    func stripQuoteMarker(_ line: String) -> String {
        var s = line
        while let first = s.first, first == " " || first == "\t" { s.removeFirst() }
        if s.first == ">" {
            s.removeFirst()
            if let first = s.first, first == " " || first == "\t" { s.removeFirst() }
        }
        return s
    }
}

import Foundation

extension MarkdownDOCXExporter.DocumentBuilder {
    // MARK: - Lists

    /// Collects the contiguous list run starting at `from` into list paragraphs
    /// and returns the XML plus the index just past the run. Each item becomes a
    /// `w:p` with `w:numPr` (`w:numId` 1 for bullets/tasks, 2 for ordered) at the
    /// nesting `w:ilvl` derived from its indent. Task items prefix a checkbox
    /// glyph; paragraph continuations indented under an item are emitted as plain
    /// body paragraphs that visually belong to the item.
    func listRun(from start: Int) -> (String, Int) {
        var output = ""
        var listDepths = MarkdownListIndent.DepthResolver(source: nsSource)
        var index = start
        // One `w:num` instance per run, allocated on the run's first ordered
        // item, so a later separate list restarts instead of continuing this
        // one's document-global counter. The instance's startOverride carries
        // the first item's literal number (`5.` starts at 5).
        var orderedNumID: Int?
        while index < blocks.count {
            let block = blocks[index]
            switch block.kind {
            case .unorderedListItem, .taskListItem(_, isOrdered: false):
                output += listItemParagraph(block, numID: 1, depth: listDepths.depth(of: block.markupRange))
                index += 1
            case .orderedListItem, .taskListItem(_, isOrdered: true):
                let numID = orderedNumID ?? beginOrderedListInstance(start: orderedMarkerNumber(of: block) ?? 1)
                orderedNumID = numID
                output += listItemParagraph(block, numID: numID, depth: listDepths.depth(of: block.markupRange))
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

    /// The literal number of an ordered item's marker (`5.` → 5), from the
    /// markup range's leading digits.
    private func orderedMarkerNumber(of block: MarkdownBlock) -> Int? {
        guard let markupRange = block.markupRange else { return nil }
        let markup = substring(markupRange)
        let digits = markup.drop { $0 == " " || $0 == "\t" }.prefix { $0.isNumber }
        return Int(digits)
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
        let runs = renderInlineRuns(in: block.contentRange)
        return "<w:p><w:pPr><w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(numID)\"/></w:numPr></w:pPr>\(prefix)\(runs)</w:p>"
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
        let body = substring(block.contentRange)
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
            if segment.offset > 0 { runs += "<w:r><w:rPr><w:rFonts w:ascii=\"Consolas\" w:hAnsi=\"Consolas\" w:cs=\"Consolas\"/></w:rPr><w:tab/></w:r>" }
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

    func quoteParagraphs(_ run: ArraySlice<MarkdownBlock>) -> String {
        let inner = run.map { stripQuoteMarker(substring($0.contentRange)) }.joined(separator: "\n")
        let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        var output = ""
        for line in trimmed.split(separator: "\n", omittingEmptySubsequences: false) {
            let runs = renderInlineString(String(line), style: RunStyle(), depth: 0)
            output += "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/></w:pPr>\(runs)</w:p>"
        }
        return output.isEmpty ? "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/></w:pPr></w:p>" : output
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

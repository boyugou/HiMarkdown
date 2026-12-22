import AppKit

extension MarkdownRTFExporter.Renderer {
    /// Walks the document's blocks into RTF paragraphs, then appends a notes
    /// section for any referenced footnotes. Each block emits one or more
    /// `\par`-terminated paragraphs.
    func renderBody() -> String {
        var output = renderBlocks(nsSource, blocks, depth: 0)
        output += footnoteSection()
        return output
    }

    /// Walks an ordered block list (the document's, or a re-parsed inner
    /// source) into RTF paragraphs. `source` is the string the blocks index
    /// into. `depth` guards recursion (blockquote / alert / footnote bodies
    /// re-enter this walk).
    func renderBlocks(_ source: NSString, _ ordered: [MarkdownBlock], depth: Int) -> String {
        guard depth <= MarkdownRTFExporter.maxNestingDepth else {
            return paragraph(MarkdownRTFExporter.escapeText(source as String))
        }
        let fencedRanges = MarkdownRangeOverlapIndex(ordered.compactMap { block in
            if case .fencedCodeBlock = block.kind { return block.sourceRange }
            return nil
        })
        var output = String()
        var index = 0
        while index < ordered.count {
            let block = ordered[index]
            if case .fencedCodeBlock = block.kind {
                // render below
            } else if fencedRanges.intersects(block.sourceRange) {
                index += 1
                continue
            }
            switch block.kind {
            case .blank, .htmlComment, .referenceDefinition,
                 .fencedCodeDelimiter, .mathBlockDelimiter, .htmlBlock,
                 .tableOfContents:
                index += 1
            case .frontMatter:
                // The editor shows front matter as a visible metadata card; export
                // must not silently drop it. `contentRange` already excludes the
                // opening/closing `---`/`+++` delimiter lines.
                let content = substring(source, block.contentRange)
                if !content.isEmpty {
                    output += codeBlock(content, language: nil)
                }
                index += 1
            case .heading(let level):
                output += headingParagraph(level: level, content: inlineFor(source, block.contentRange))
                index += 1
            case .paragraph:
                let runEnd = runOf(ordered, from: index) { if case .paragraph = $0.kind { return true }; return false }
                // Soft-wrapped lines join with `\line`, but a hard line break
                // (`  \n` or `\`+`\n`) already emitted `\line` via its inline
                // `.hardLineBreak` span (the only producer of `\line `), so adding
                // another join would double it into a blank line.
                var joined = ""
                for blockInRun in ordered[index..<runEnd] {
                    let piece = inlineFor(source, blockInRun.contentRange)
                    if !joined.isEmpty, !joined.hasSuffix("\\line ") { joined += "\\line " }
                    joined += piece
                }
                output += paragraph(joined)
                index = runEnd
            case .quote:
                var runEnd = index + 1
                while runEnd < ordered.count, ordered[runEnd].kind == .quote { runEnd += 1 }
                let innerSource = ordered[index..<runEnd]
                    .map { substring(source, $0.contentRange) }
                    .joined(separator: "\n")
                output += quoteBlock(innerSource, depth: depth)
                index = runEnd
            case .unorderedListItem, .orderedListItem, .taskListItem:
                let (rtf, runEnd) = renderListRun(source, ordered, from: index)
                output += rtf
                index = runEnd
            case .fencedCodeBlock(let language):
                // A Mermaid diagram has no RTF rendering; label its source as a
                // diagram (matching the DOCX exporter) so a reader knows the code
                // block is a diagram definition, not ordinary code.
                if language?.lowercased() == "mermaid" {
                    output += captionParagraph("Diagram (Mermaid)")
                }
                output += codeBlock(substring(source, block.contentRange), language: language)
                index += 1
            case .indentedCodeBlock:
                var runEnd = index + 1
                while runEnd < ordered.count, ordered[runEnd].kind == .indentedCodeBlock { runEnd += 1 }
                let body = ordered[index..<runEnd].map { substring(source, $0.contentRange) }.joined(separator: "\n")
                output += codeBlock(body, language: nil)
                index = runEnd
            case .thematicBreak:
                output += thematicBreakParagraph()
                index += 1
            case .tableHeaderRow:
                let (rtf, consumed) = renderTable(source, ordered, headerIndex: index)
                output += rtf
                index += consumed
            case .tableSeparatorRow:
                let (rtf, consumed) = renderHeaderlessTable(source, ordered, separatorIndex: index)
                output += rtf
                index += consumed
            case .tableDataRow:
                output += paragraph(inlineFor(source, block.contentRange))
                index += 1
            case .alert(let kind):
                output += alertBlock(kind: kind, block: block, source: source, depth: depth)
                index += 1
            case .mathBlock:
                // Block math has no RTF typesetting; label the LaTeX source as an
                // equation (matching the DOCX exporter) so it reads as a degraded
                // equation rather than anonymous code.
                output += captionParagraph("Equation")
                output += codeBlock(substring(source, block.contentRange), language: "math")
                index += 1
            case .footnoteDefinition:
                index = consumeFootnoteDefinition(source, ordered, from: index)
            case .definitionTerm:
                output += headingless(boldParagraph: inlineFor(source, block.contentRange))
                index += 1
            case .definitionDescription:
                output += indentedParagraph(inlineFor(source, block.contentRange), twips: 360)
                index += 1
            }
        }
        return output
    }

    /// Inline content for a block range, against `source`. Routed through the
    /// substring re-parse when `source` is not the document, so spans resolve
    /// against the correct string.
    private func inlineFor(_ source: NSString, _ range: NSRange) -> String {
        if source === nsSource {
            return renderInline(in: range)
        }
        return renderInlineMarkdown(substring(source, range))
    }

    /// First index at or after `start` where `predicate` stops holding.
    func runOf(_ blocks: [MarkdownBlock], from start: Int, while predicate: (MarkdownBlock) -> Bool) -> Int {
        var end = start
        while end < blocks.count, predicate(blocks[end]) { end += 1 }
        return end
    }

    // MARK: - Paragraph builders

    /// A body paragraph: reset paragraph properties, emit runs, terminate with
    /// `\par`. The leading `\pard` clears any indent/list state from a prior
    /// paragraph so blocks do not inherit each other's formatting.
    func paragraph(_ runs: String) -> String {
        "\\pard\\sa120 " + runs + "\\par\n"
    }

    private func headingless(boldParagraph runs: String) -> String {
        "\\pard\\sa80 " + group("\\b ", runs) + "\\par\n"
    }

    private func indentedParagraph(_ runs: String, twips: Int) -> String {
        "\\pard\\li\(twips)\\sa120 " + runs + "\\par\n"
    }

    /// A small italic caption labelling a degraded block (math / Mermaid), so a
    /// reader knows the code that follows is an equation or diagram definition.
    private func captionParagraph(_ label: String) -> String {
        "\\pard\\sa40 " + group("\\i ", MarkdownRTFExporter.escapeText(label)) + "\\par\n"
    }

    /// Heading paragraph: larger font (scaled by level) and bold.
    private func headingParagraph(level: Int, content: String) -> String {
        let clamped = max(1, min(6, level))
        // 1 -> 32pt … 6 -> 13pt, in half-points.
        let sizes = [64, 56, 48, 40, 32, 26]
        let fs = sizes[clamped - 1]
        return "\\pard\\sa120\\sb120\\fs\(fs)\\b " + content + "\\b0\\fs\(MarkdownRTFExporter.bodyHalfPoints)\\par\n"
    }

    /// Blockquote: italic, indented, with a left border bar. The inner source
    /// is re-parsed so nested structure (lists, headings) survives.
    private func quoteBlock(_ innerSource: String, depth: Int) -> String {
        let sub = innerSource as NSString
        let innerBlocks = MarkdownParser(syntaxOptions: syntaxOptions).parse(innerSource).blocks
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        var body = renderBlocks(sub, innerBlocks, depth: depth + 1)
        // Indent and add a left bar to each paragraph in the body by prefixing
        // the paragraph property set. The simplest reliable form is to wrap the
        // whole quote in its own indented paragraph block when it is plain
        // prose; for structured inner content the inner paragraphs already
        // carry `\pard`, so re-inject indent markers.
        body = MarkdownRTFExporter.appendingToParagraphMarks(
            body,
            suffix: "\\li360\\box\\brdrl\\brdrw30\\brdrcf\(colorIndex(for: NSColor.systemGray))"
        )
        return body
    }

    /// Alert callout: strip the `>` markers, render the body, and prefix the
    /// kind as a bold label paragraph.
    private func alertBlock(
        kind: MarkdownBlock.AlertKind,
        block: MarkdownBlock,
        source: NSString,
        depth: Int
    ) -> String {
        let raw = substring(source, block.contentRange)
        let stripped = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                var s = String(line)
                while let f = s.first, f == " " || f == "\t" { s.removeFirst() }
                if s.first == ">" { s.removeFirst(); if let f = s.first, f == " " || f == "\t" { s.removeFirst() } }
                return s
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let label = kind.rawValue.uppercased()
        // The label stands at the side where the text of the callout starts.
        let direction = MarkdownWritingDirection.startsAtRight(stripped) ? "\\rtlpar\\qr\\lin360" : ""
        var output = "\\pard\(direction)\\li360\\sb120 " + group("\\b ", MarkdownRTFExporter.escapeText(
            label
        )) + "\\par\n"
        let innerBlocks = MarkdownParser(syntaxOptions: syntaxOptions).parse(stripped).blocks
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        var body = renderBlocks(stripped as NSString, innerBlocks, depth: depth + 1)
        body = MarkdownRTFExporter.appendingToParagraphMarks(body, suffix: "\\li360")
        output += body
        return output
    }

    /// Fenced or indented code: monospace, preserving line breaks via `\line`.
    private func codeBlock(_ body: String, language: String?) -> String {
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        let escaped = lines.map { MarkdownRTFExporter.escapeText(String($0)) }.joined(separator: "\\line ")
        return "\\pard\\sa120\\li120\\f1 " + escaped + "\\f0\\par\n"
    }

    /// Thematic break: an empty paragraph with a bottom border rule.
    private func thematicBreakParagraph() -> String {
        "\\pard\\brdrb\\brdrs\\brdrw20\\sa120 \\par\n"
    }

    // MARK: - Footnotes

    /// Renders the trailing notes section for footnotes referenced in the
    /// document, one indented paragraph per note. Skips definitions whose label
    /// was never referenced.
    private func footnoteSection() -> String {
        let referenced = Set(spans.compactMap { span -> String? in
            if case let .footnoteReference(label) = span.kind { return label } else { return nil }
        })
        let used = footnotes.filter { referenced.contains($0.label) }
        guard !used.isEmpty else { return "" }
        var output = "\\pard\\sb240\\brdrt\\brdrs\\brdrw10\\sa120 " + group(
            "\\b ",
            MarkdownRTFExporter.escapeText("Notes")
        ) + "\\par\n"
        for note in used {
            let marker = group("\\super ", MarkdownRTFExporter.escapeText(footnoteNumberText(for: note.label)))
            output += "\\pard\\li240\\sa80 " + marker + " " + note.body + "\\par\n"
        }
        return output
    }

    /// Collects a footnote definition and its indented continuation lines into
    /// `footnotes`, returning the index just past the consumed lines. A
    /// repeated label is dropped.
    private func consumeFootnoteDefinition(_ source: NSString, _ ordered: [MarkdownBlock], from index: Int) -> Int {
        let block = ordered[index]
        var contEnd = index + 1
        var continuationLines: [String] = []
        while contEnd < ordered.count {
            if case .blank = ordered[contEnd].kind { continuationLines.append(""); contEnd += 1; continue }
            guard MarkdownRTFExporter.leadingWhitespace(of: ordered[contEnd].sourceRange, in: source) >= 4
            else { break }
            let line = substring(source, ordered[contEnd].sourceRange)
            continuationLines.append(String(line.drop { $0 == " " || $0 == "\t" }))
            contEnd += 1
        }
        while continuationLines.last == "" { continuationLines.removeLast() }
        if let label = MarkdownRTFExporter.footnoteLabel(block: block, in: source),
           !footnotes.contains(where: { $0.label == label }) {
            let firstLine = String(substring(source, block.contentRange).drop { $0 == " " || $0 == "\t" })
            let full = ([firstLine] + continuationLines).joined(separator: " ")
            footnotes.append((label: label, body: renderInlineMarkdown(full)))
        }
        return contEnd
    }
}

extension MarkdownRTFExporter {
    /// The label of a footnote definition (`[^label]:` → `label`), or `nil`.
    static func footnoteLabel(block: MarkdownBlock, in source: NSString) -> String? {
        guard let markupRange = block.markupRange else { return nil }
        let location = max(0, markupRange.location)
        let length = max(0, min(markupRange.length, source.length - location))
        guard length > 0 else { return nil }
        let markup = source.substring(with: NSRange(location: location, length: length))
        guard markup.hasPrefix("[^"), let closing = markup.firstIndex(of: "]") else { return nil }
        let start = markup.index(markup.startIndex, offsetBy: 2)
        return String(markup[start..<closing])
    }

    /// Count of leading space/tab columns in `range` (tabs count as one).
    static func leadingWhitespace(of range: NSRange, in source: NSString) -> Int {
        MarkdownListIndent.leadingWhitespaceColumns(of: range, in: source)
    }

    /// Appends `suffix` to every STRUCTURAL `\pard` control word in already-
    /// escaped RTF. A plain string replacement also matched the tail of an
    /// escaped literal backslash followed by "pard" (`\\pard` — a quoted RTF
    /// example in the document), injecting indent control words into visible
    /// text. A control word starts at the last backslash of an ODD run.
    static func appendingToParagraphMarks(_ body: String, suffix: String) -> String {
        var out = ""
        out.reserveCapacity(body.count + suffix.count * 4)
        var index = body.startIndex
        while index < body.endIndex {
            guard body[index] == "\\" else {
                out.append(body[index])
                index = body.index(after: index)
                continue
            }
            var run = 0
            var j = index
            while j < body.endIndex, body[j] == "\\" {
                run += 1
                j = body.index(after: j)
            }
            out += String(repeating: "\\", count: run)
            if run % 2 == 1, body[j...].hasPrefix("pard") {
                out += "pard" + suffix
                index = body.index(j, offsetBy: 4)
            } else {
                index = j
            }
        }
        return out
    }
}

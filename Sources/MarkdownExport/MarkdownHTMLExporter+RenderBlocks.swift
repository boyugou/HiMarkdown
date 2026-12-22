import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownHTMLExporter.Renderer {
    func render(blocks: [MarkdownBlock]) -> String {
        let equationNumbering = MarkdownEquationLabels.numbering(in: blocks, source: nsSource as String)
        equationNumberByLocation = equationNumbering.byBlockLocation
        equationNumbersByLabel = equationNumbering.byLabel
        headingSlugs = MarkdownHTMLExporter.assignHeadingSlugs(blocks: blocks, renderer: self)
        for block in blocks where block.kind == .footnoteDefinition {
            if let label = extractFootnoteLabel(block: block) { footnoteScope.define(label) }
        }
        // Skip per-line blocks inside a `.fencedCodeBlock` (the parser emits
        // them for the editor) so the fenced body renders once, not also as
        // a trailing `<p>`.
        let fencedCodeRanges = MarkdownRangeOverlapIndex(blocks.compactMap { block in
            if case .fencedCodeBlock = block.kind { return block.sourceRange }
            return nil
        })
        let tableRenderer = MarkdownHTMLTableRenderer(
            nsSource: nsSource,
            renderInlineSnippet: {
                MarkdownHTMLExporter.renderInlineMarkdown(
                    $0,
                    syntaxOptions: self.syntaxOptions,
                    footnoteScope: self.footnoteScope
                )
            }
        )
        var output: [String] = []
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            // Skip per-line classifications inside a fenced body (see above);
            // the `.fencedCodeBlock` itself renders the body once.
            if case .fencedCodeBlock = block.kind {
                // fall through to switch
            } else if fencedCodeRanges.intersects(block.sourceRange) {
                index += 1
                continue
            }
            let start = index
            let outputCount = output.count
            defer {
                if output.count > outputCount {
                    output[outputCount] = addingDirection(to: output[outputCount], from: blocks[start..<index])
                    if tablesScroll, block.kind == .tableHeaderRow || block.kind == .tableSeparatorRow {
                        output[outputCount] = "<div class=\"table-scroll\">\(output[outputCount])</div>"
                    }
                }
            }
            switch block.kind {
            case .blank, .htmlComment, .referenceDefinition,
                 .fencedCodeDelimiter, .mathBlockDelimiter:
                index += 1
            case .frontMatter:
                // The editor shows front matter as a visible metadata card
                // (MarkdownAttributeRenderer+FrontMatterCard); export must not
                // silently drop it. `contentRange` already excludes the
                // opening/closing `---`/`+++` delimiter lines.
                let content = safeSubstring(block.contentRange)
                if !content.isEmpty {
                    output
                        .append(
                            "<pre class=\"front-matter\" spellcheck=\"false\"><code>\(escapeHTML(content))</code></pre>"
                        )
                }
                index += 1
            case .htmlBlock:
                // Allow-listed tag, but sanitize its attributes (strip
                // on*/style, clamp href/src schemes) — see sanitizeRawHTMLBlock.
                output.append(sanitizeRawHTMLBlock(safeSubstring(block.sourceRange)))
                index += 1
            case .heading(let level):
                let inline = renderInline(in: block.contentRange)
                let clamped = max(1, min(6, level))
                let slug = headingSlugs[block.sourceRange.location] ?? ""
                output.append("<h\(clamped) id=\"\(escapeAttribute(slug))\">\(inline)</h\(clamped)>")
                index += 1
            case .tableOfContents:
                // Skip the directive entirely when there are no headings —
                // otherwise an empty string in the joined output produces a
                // stray leading blank line.
                let toc = MarkdownHTMLExporter.tableOfContents(blocks: blocks, slugs: headingSlugs, renderer: self)
                if !toc.isEmpty {
                    let title = blocks.first { if case .heading = $0.kind { true } else { false } }
                    output.append(addingDirection(to: toc, text: title.map { safeSubstring($0.contentRange) } ?? ""))
                }
                index += 1
            case .quote:
                // Re-render the joined inner source (headings/lists/nested
                // quotes work). CommonMark lazy continuation: a non-`>` line
                // directly after a `>` line (no blank between) joins the quote.
                var runEnd = index + 1
                while runEnd < blocks.count {
                    if blocks[runEnd].kind == .quote { runEnd += 1; continue }
                    if case .paragraph = blocks[runEnd].kind, runEnd > index,
                       blocks[runEnd - 1].kind == .quote || blocks[runEnd - 1].kind == .paragraph {
                        runEnd += 1; continue
                    }
                    break
                }
                let innerSource = blocks[index..<runEnd]
                    .map { safeSubstring($0.contentRange) }
                    .joined(separator: "\n")
                let inner = blockquoteInnerHTML(innerSource)
                output.append("<blockquote>\(inner)</blockquote>")
                index = runEnd
            case .unorderedListItem, .orderedListItem, .taskListItem:
                // `renderListRun` collects the run (absorbing paragraph
                // continuations, indented fenced code, blockquotes, and
                // pipe tables) and renders the nested `<ul>`/`<ol>`.
                let (html, runEnd) = renderListRun(blocks: blocks, from: index)
                output.append(html)
                index = runEnd
            case .fencedCodeBlock(let language):
                let body = escapeHTML(safeSubstring(block.contentRange))
                if language?.lowercased() == "math" {
                    // Fenced math (`math`-tagged) fence: render as display math
                    // (MathJax loader injected in <head>), not as source code.
                    output.append("<div class=\"math math-block\">\\[\(body)\\]</div>")
                } else if language?.lowercased() == "mermaid" {
                    // Mermaid reads the element's decoded text content and
                    // replaces it with the rendered diagram (loader in <head>).
                    output.append("<pre spellcheck=\"false\" class=\"mermaid\">\(body)</pre>")
                } else if let language, !language.isEmpty {
                    output
                        .append(
                            "<pre spellcheck=\"false\"><code class=\"language-\(escapeAttribute(language))\">\(MarkdownHTMLExporter.highlightedCodeHTML(safeSubstring(block.contentRange), language: language))</code></pre>"
                        )
                } else {
                    output.append("<pre spellcheck=\"false\"><code>\(body)</code></pre>")
                }
                index += 1
            case .indentedCodeBlock:
                let (html, runEnd) = renderIndentedCodeRun(blocks: blocks, from: index)
                output.append(html)
                index = runEnd
            case .thematicBreak:
                output.append("<hr>")
                index += 1
            case .tableHeaderRow:
                let (html, consumed) = tableRenderer.renderTable(blocks: blocks, headerIndex: index)
                output.append(html)
                index += consumed
            case .tableSeparatorRow:
                // Reached directly (not consumed by a standard table): a headerless table.
                let (html, consumed) = tableRenderer.renderHeaderlessTable(blocks: blocks, separatorIndex: index)
                output.append(html)
                index += consumed
            case .tableDataRow:
                // Orphan data row without a preceding header; treat as paragraph.
                output.append("<p>\(renderInline(in: block.contentRange))</p>")
                index += 1
            case .footnoteDefinition:
                index = consumeFootnoteDefinition(block: block, blocks: blocks, from: index)
            case .alert(let kind):
                let body = renderAlertBody(block: block)
                output.append("<blockquote class=\"alert alert-\(kind.rawValue)\">\(body)</blockquote>")
                index += 1
            case .mathBlock:
                // Wrap the LaTeX in MathJax display delimiters so the
                // exported document renders the math when MathJax is loaded
                // (injected in <head> only when the document contains math).
                output.append(displayMathBlockHTML(
                    safeSubstring(block.contentRange),
                    location: block.sourceRange.location
                ))
                index += 1
            case .definitionTerm, .definitionDescription:
                let (html, runEnd) = renderDefinitionListRun(blocks: blocks, from: index)
                output.append(html)
                index = runEnd
            case .paragraph:
                let (html, runEnd) = renderParagraphRun(blocks: blocks, from: index)
                output.append(html)
                index = runEnd
            }
        }

        if let footnotes = renderFootnotes() { output.append(footnotes) }

        return output.joined(separator: "\n")
    }
}

import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    func renderNestedBlocks(_ source: String) -> String {
        let depth = nestingDepth + 1
        guard depth <= MarkdownHTMLExporter.maxRenderNestingDepth else {
            return "<p>\(escapeHTMLText(source))</p>"
        }
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        return MarkdownHTMLExporter.renderBody(
            from: source, parsed: parsed, syntaxOptions: syntaxOptions, nestingDepth: depth,
            footnoteScope: MarkdownHTMLFootnoteScope(parent: footnoteScope), tablesScroll: tablesScroll
        )
    }

    /// Renders a blockquote's inner source. Fast-path: if no line begins (after
    /// ≤3 leading spaces) with a character that can open a block-level
    /// construct, the inner is a single paragraph — render it inline-only
    /// without invoking the full block parser. Otherwise fall back to a full
    /// recursive `htmlBody` so nested constructs (heading, list, nested quote,
    /// …) still work. On a 200-blockquote pure-prose document this cuts export
    /// time from ~180ms to ~8ms.
    func blockquoteInnerHTML(_ source: String) -> String {
        guard !source.isEmpty else { return "" }
        // A blank line inside the quote splits the body into paragraphs (per
        // CommonMark example 207), so route through full block rendering.
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        let hasBlankSeparator = lines.contains { line in
            line.allSatisfy { $0 == " " || $0 == "\t" }
        }
        let hasBlockMarker = lines.contains { line in
            var seen = 0
            for c in line {
                if c == " " || c == "\t" {
                    seen += 1
                    // Indented code, or text that goes on with the line above.
                    if seen > 3 { return true }
                    continue
                }
                switch c {
                case "#", ">", "-", "*", "+", "`", "~", "|", "$", "=", "[", "!", "<": return true
                case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9": return true
                default: return false
                }
            }
            return false
        }
        if hasBlankSeparator || hasBlockMarker {
            return renderNestedBlocks(source)
        }
        let inline = MarkdownHTMLExporter.renderInlineMarkdown(
            source,
            syntaxOptions: syntaxOptions,
            suppressLinks: suppressLinks,
            footnoteScope: footnoteScope
        )
        return "<p>\(inline)</p>"
    }

    /// Renders a run of consecutive `.paragraph` lines (one source line per
    /// block) as a single `<p>`, returning the HTML and the index just past the
    /// run. The run is rendered over one contiguous range from the first line's
    /// content start to the last line's content end: the intervening `\n`
    /// renders as literal whitespace (a hard line break renders its own `<br>`
    /// via its span), and a cross-line emphasis span — whose source range spans
    /// the newline — is found as a single top-level span over the run.
    func renderParagraphRun(blocks: [MarkdownBlock], from index: Int) -> (html: String, runEnd: Int) {
        let runEnd = collectRunEnd(blocks: blocks, from: index) {
            if case .paragraph = $0.kind { return true }
            return false
        }
        let runStart = blocks[index].contentRange.location
        let lastContent = blocks[runEnd - 1].contentRange
        let runRange = NSRange(
            location: runStart,
            length: (lastContent.location + lastContent.length) - runStart
        )
        return ("<p>\(renderInline(in: runRange, isWholeBlock: true))</p>", runEnd)
    }

    /// First index at or after `start` where `predicate` stops holding, used to
    /// gather a run of like-kinded blocks (quotes, list items, paragraphs, …).
    func collectRunEnd(
        blocks: [MarkdownBlock],
        from start: Int,
        while predicate: (MarkdownBlock) -> Bool
    ) -> Int {
        var end = start
        while end < blocks.count, predicate(blocks[end]) {
            end += 1
        }
        return end
    }

    /// Bounds-checked substring of the source for `range`, empty when the range
    /// is out of bounds or empty.
    func safeSubstring(_ range: NSRange) -> String {
        let location = max(0, range.location)
        let length = max(0, min(range.length, nsSource.length - location))
        guard location <= nsSource.length, length > 0 else { return "" }
        return nsSource.substring(with: NSRange(location: location, length: length))
    }

    /// Renders a definition list run beginning at a `dt`/`dd` block. Absorbs
    /// indented paragraph blocks (with optional intervening blank lines) into
    /// the most recent `<dd>` so a description can span multiple soft-broken
    /// lines or, when blank-separated, multiple `<p>` paragraphs — matching
    /// the PHP-Markdown-Extra / Pandoc definition-list extension.
    func renderDefinitionListRun(blocks: [MarkdownBlock], from index: Int) -> (html: String, runEnd: Int) {
        // Per-`<dd>` accumulator: a list of rendered paragraphs. A single
        // entry stays inline (no `<p>` wrapper); two or more become wrapped
        // paragraphs inside the `<dd>`.
        struct Item { var isTerm: Bool; var paragraphs: [String] }
        var items: [Item] = []
        var i = index
        var sawBlank = false
        while i < blocks.count {
            let block = blocks[i]
            if case .definitionTerm = block.kind {
                items.append(Item(isTerm: true, paragraphs: [renderInline(in: block.contentRange)]))
                sawBlank = false
                i += 1
            } else if case .definitionDescription = block.kind {
                items.append(Item(isTerm: false, paragraphs: [renderInline(in: block.contentRange)]))
                sawBlank = false
                i += 1
            } else if case .blank = block.kind, let last = items.last, !last.isTerm {
                sawBlank = true
                i += 1
            } else if case .paragraph = block.kind,
                      let lastIndex = items.lastIndex(where: { _ in true }),
                      !items[lastIndex].isTerm,
                      isIndentedDefinitionContinuation(block) {
                let trimmed = trimmingLeadingWhitespace(block.contentRange)
                let inline = renderInline(in: trimmed)
                if sawBlank {
                    items[lastIndex].paragraphs.append(inline)
                } else {
                    let last = items[lastIndex].paragraphs.count - 1
                    items[lastIndex].paragraphs[last] += "\n" + inline
                }
                sawBlank = false
                i += 1
            } else {
                break
            }
        }
        let html = "<dl>" + items.map { item -> String in
            let tag = item.isTerm ? "dt" : "dd"
            if item.paragraphs.count == 1 {
                return "<\(tag)>\(item.paragraphs[0])</\(tag)>"
            }
            return "<\(tag)>" + item.paragraphs.map { "<p>\($0)</p>" }.joined() + "</\(tag)>"
        }.joined() + "</dl>"
        return (html, i)
    }

    /// True when `block` is a paragraph indented by at least two spaces — the
    /// content column after `:` in a definition list — and therefore a
    /// continuation of the most recent description.
    private func isIndentedDefinitionContinuation(_ block: MarkdownBlock) -> Bool {
        MarkdownHTMLExporter.lineIndent(of: block, in: nsSource) >= 2
    }

    /// Renders an indented code block run starting at `blocks[index]` and
    /// returns the resulting `<pre><code>` HTML plus the index past the run.
    /// Per CommonMark example 109, blank lines between indented code lines
    /// remain part of the same block; the scan absorbs both indented-code
    /// and blank blocks but stops just past the last indented-code line so a
    /// trailing blank stays outside the code.
    func renderIndentedCodeRun(blocks: [MarkdownBlock], from index: Int) -> (html: String, runEnd: Int) {
        var cursor = index + 1
        var lastCodeIndex = index
        while cursor < blocks.count {
            if blocks[cursor].kind == .indentedCodeBlock {
                lastCodeIndex = cursor
                cursor += 1
            } else if case .blank = blocks[cursor].kind {
                cursor += 1
            } else {
                break
            }
        }
        let absorbedEnd = lastCodeIndex + 1
        let body = blocks[index..<absorbedEnd]
            .map { block -> String in
                if case .blank = block.kind { return "" }
                return escapeHTML(safeSubstring(block.contentRange))
            }
            .joined(separator: "\n")
        return ("<pre spellcheck=\"false\"><code>\(body)</code></pre>", absorbedEnd)
    }

    /// HTML for an alert callout body: strips the `>` quote markers from each
    /// line, then renders inline (the common simple-body case) or as full
    /// block markdown when the body opens a list, heading, code fence, or
    /// nested blockquote so embedded structure survives.
    func renderAlertBody(block: MarkdownBlock) -> String {
        let raw = safeSubstring(block.contentRange)
        let stripped = raw
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { stripQuoteMarker(String($0)) }
            .joined(separator: "\n")
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        if alertBodyContainsBlockMarkup(trimmed) {
            return renderNestedBlocks(trimmed)
        }
        // Render inline markdown (bold, italic, code, links, …) inside the
        // alert body rather than emitting it as escaped literal text. Wrap in a
        // `<p>` so the `blockquote.alert > :first-child`/`:last-child` margin
        // rules apply, matching the block-markup branch above.
        let inline = MarkdownHTMLExporter.renderInlineMarkdown(
            trimmed,
            syntaxOptions: syntaxOptions,
            footnoteScope: footnoteScope
        )
        .replacingOccurrences(of: "\n", with: "<br>")
        return "<p>\(inline)</p>"
    }

    /// True when the alert body opens a block-level construct (list / heading
    /// / fenced code / nested blockquote). The check is line-level and
    /// intentionally permissive: a false positive only swaps the body into the
    /// block renderer (still correct, just wraps short prose in `<p>`).
    private func alertBodyContainsBlockMarkup(_ text: String) -> Bool {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let stripped = line.drop { $0 == " " || $0 == "\t" }
            guard let first = stripped.first else { continue }
            if first == "#" || first == ">" || first == "|" { return true }
            if syntaxOptions.footnotes, stripped.hasPrefix("[^"), stripped.contains("]:") { return true }
            if first == "`" && stripped.hasPrefix("```") { return true }
            if first == "~" && stripped.hasPrefix("~~~") { return true }
            if first == "$" && stripped.hasPrefix("$$") { return true }
            // Thematic break: a line of only `-`/`*`/`_` (with possible
            // spaces), 3+ markers. `***` / `---` / `___`.
            if first == "-" || first == "*" || first == "_" {
                let condensed = stripped.filter { !$0.isWhitespace }
                if condensed.count >= 3, condensed.allSatisfy({ $0 == first }) { return true }
            }
            if (first == "-" || first == "*" || first == "+"), stripped.count > 1,
               stripped[stripped.index(after: stripped.startIndex)] == " " { return true }
            if first.isNumber {
                let afterDigits = stripped.drop { $0.isNumber }
                if let marker = afterDigits.first, marker == "." || marker == ")",
                   afterDigits.count > 1,
                   afterDigits[afterDigits.index(after: afterDigits.startIndex)] == " " {
                    return true
                }
            }
        }
        return false
    }

    private func stripQuoteMarker(_ line: String) -> String {
        var s = line
        while let first = s.first, first == " " || first == "\t" { s.removeFirst() }
        if s.first == ">" {
            s.removeFirst()
            if let first = s.first, first == " " || first == "\t" {
                s.removeFirst()
            }
        }
        return s
    }

    /// The label of a footnote definition (`[^label]:` → `label`), or `nil`.
    func extractFootnoteLabel(block: MarkdownBlock) -> String? {
        guard let markupRange = block.markupRange else { return nil }
        let markup = safeSubstring(markupRange)
        guard markup.hasPrefix("[^"),
              let closing = markup.firstIndex(of: "]") else { return nil }
        let start = markup.index(markup.startIndex, offsetBy: 2)
        return String(markup[start..<closing])
    }
}

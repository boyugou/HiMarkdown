import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownHTMLExporter.Renderer {
    /// Renders a list run starting at `blocks[index]` and returns the resulting
    /// HTML plus the index past the run. Absorbs paragraph continuations,
    /// fenced code blocks, blockquotes, and pipe tables that are indented
    /// under the open item, so a list item's child blocks render inside its
    /// `<li>` rather than as siblings.
    /// True when an indented continuation's stripped text starts a block-level
    /// construct whose body fits in this one block — blockquote or ATX heading.
    /// Fences are excluded: a fenced code block spans multiple lines that the
    /// parser tags as separate indented-code blocks here, and re-parsing each
    /// line individually would produce a string of empty `<pre><code>` blocks.
    func indentedContinuationOpensBlock(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        return first == ">" || first == "#"
    }

    func renderListRun(blocks: [MarkdownBlock], from index: Int) -> (html: String, runEnd: Int) {
        let runEnd = MarkdownHTMLExporter.collectListRun(blocks: blocks, from: index, in: nsSource)
        // Per-line blocks (paragraph, …) that fall inside an absorbed fenced
        // code block are already represented by the fenced block; skip them
        // to avoid duplicating the body as both `<pre>` and `<p>`.
        let runFencedRanges = MarkdownRangeOverlapIndex(blocks[index..<runEnd].compactMap { block in
            if case .fencedCodeBlock = block.kind { return block.sourceRange }
            return nil
        })
        var listDepths = MarkdownListIndent.DepthResolver(source: nsSource)
        var entries: [MarkdownHTMLExporter.ListEntry] = []
        var pendingBlank = false
        var quoteLines: [String] = []   // accumulates consecutive `>` lines under the current item
        var tableLines: [String] = []   // accumulates consecutive table rows under the current item
        var quoteAttachIndex: Int = -1  // entry index the pending quote attaches to
        var tableAttachIndex: Int = -1
        // Accumulates a fenced code block's lines (open, body, close) nested
        // under a list item at an indentation the parser tags as separate
        // per-line `.indentedCodeBlock`s (see the `.indentedCodeBlock` branch
        // below for why the fence can't be recognized per-line).
        var codeFenceLines: [String] = []
        var codeFenceOpener: (marker: Character, count: Int)?
        var codeFenceAttachIndex: Int = -1
        var codeFenceDedentColumns: Int = 0
        // The deepest open entry whose content-column is ≤ `indent`. A later
        // entry at the same depth or above has closed an entry: text three
        // columns in, below `10. b`, does not belong to `9. a`. Falls back to
        // the most recent entry when no match exists.
        func entryIndexFor(indent: Int) -> Int {
            guard !entries.isEmpty else { return -1 }
            var openDepth = Int.max
            for i in stride(from: entries.count - 1, through: 0, by: -1) where entries[i].depth < openDepth {
                if entries[i].contentIndent <= indent { return i }
                openDepth = entries[i].depth
            }
            return entries.count - 1
        }
        // True if any entry after `target` has a depth >= target's depth — i.e.
        // a sublist child has already been emitted, so the absorbed block
        // should attach to the target's `postChildrenContinuations` (after the
        // sublist) rather than its `bodyContinuations` (before).
        func isPostChildren(targetIndex i: Int) -> Bool {
            guard i >= 0, i < entries.count - 1 else { return false }
            let targetDepth = entries[i].depth
            for j in (i + 1)..<entries.count where entries[j].depth > targetDepth { return true }
            return false
        }
        func appendAttachedBlock(_ html: String, target: Int) {
            guard target >= 0 else { return }
            if isPostChildren(targetIndex: target) {
                entries[target].postChildrenContinuations.append(html)
            } else {
                entries[target].bodyContinuations.append(html)
            }
        }
        func flushPendingQuote() {
            guard !quoteLines.isEmpty, quoteAttachIndex >= 0 else { quoteLines = []; return }
            let inner = renderNestedBlocks(quoteLines.joined(separator: "\n"))
            appendAttachedBlock("<blockquote>\(inner)</blockquote>", target: quoteAttachIndex)
            quoteLines = []
            quoteAttachIndex = -1
        }
        func flushPendingTable() {
            guard !tableLines.isEmpty, tableAttachIndex >= 0 else { tableLines = []; return }
            let stripped = tableLines.map { line -> String in
                var s = line
                while let first = s.first, first == " " || first == "\t" { s.removeFirst() }
                return s
            }
            let inner = renderNestedBlocks(stripped.joined(separator: "\n"))
            appendAttachedBlock(inner, target: tableAttachIndex)
            tableLines = []
            tableAttachIndex = -1
        }
        // Flushes an accumulated fence, however it ends: a matched closer, or
        // the run simply stopping (blank line, list marker, end of run) with
        // the fence still open — `htmlBody` already renders an unterminated
        // top-level fence as running to the end of its source, so handing it
        // the same un-closed lines produces the same, correct behavior.
        func flushPendingCodeFence() {
            guard !codeFenceLines.isEmpty, codeFenceAttachIndex >= 0 else {
                codeFenceLines = []; codeFenceOpener = nil; codeFenceAttachIndex = -1
                return
            }
            // The fence's own governing indent is whatever is common to every
            // accumulated line (its own leading whitespace can exceed the
            // list item's `contentIndent` by up to 3 columns and still be a
            // fence, per `fenceOpener(inLine:)`'s own ≤3 rule) — not a fixed
            // `contentIndent` subtraction, which would leave a residual
            // indent on every line when the fence itself is indented more
            // than the bare minimum.
            let dedented = stripCommonLeadingIndent(codeFenceLines.joined(separator: "\n"))
            let blockHTML = renderNestedBlocks(dedented)
            appendAttachedBlock(blockHTML, target: codeFenceAttachIndex)
            codeFenceLines = []
            codeFenceOpener = nil
            codeFenceAttachIndex = -1
        }
        // Strips up to `columns` leading space/tab characters — the list
        // item's own governing indent — while preserving any indentation
        // beyond it. Used only to test a line against `fenceOpener(inLine:)`/
        // `isFenceCloser(_:forOpener:)`, which need the item's OWN prefix
        // removed before checking the ≤3-columns-of-residual-indent rule;
        // the fence's actual body content is dedented separately at flush,
        // by the common indent across the whole accumulated run (see
        // `flushPendingCodeFence`), since the fence's own indentation can
        // exceed `contentIndent` by up to 3 columns.
        func dedent(_ line: String, columns: Int) -> String {
            var result = Substring(line)
            var dropped = 0
            while dropped < columns, let first = result.first, first == " " || first == "\t" {
                result.removeFirst()
                dropped += 1
            }
            return String(result)
        }
        func flushPendingBlocks() { flushPendingQuote(); flushPendingTable(); flushPendingCodeFence() }
        // A `.paragraph` line indented like code is an indented line the parser
        // demoted because it continues the text above it. List context decides what
        // such a line means (continuation, nested block, or code inside the item), so
        // it takes the same path as an `.indentedCodeBlock` line.
        func isIndentedLine(_ block: MarkdownBlock) -> Bool {
            switch block.kind {
            case .indentedCodeBlock:
                return true
            case .paragraph:
                let range = block.sourceRange
                guard range.length > 0, NSMaxRange(range) <= nsSource.length else { return false }
                return nsSource.character(at: range.location) == 0x09
                    || MarkdownHTMLExporter.leadingWhitespace(of: range, in: nsSource) >= 4
            default:
                return false
            }
        }
        func attach(_ html: String, indent: Int) {
            appendAttachedBlock(html, target: entryIndexFor(indent: indent))
        }
        for block in blocks[index..<runEnd] {
            // Per-line classifications inside an absorbed fenced body (the parser
            // emits a `.heading`/`.quote`/`.indentedCodeBlock`/… for each line as
            // well as the wrapping `.fencedCodeBlock`) would each re-emit the body
            // alongside the fence's own render. Skip them — only the
            // `.fencedCodeBlock` itself renders the body — mirroring the
            // top-level loop's all-kinds fenced guard.
            if case .fencedCodeBlock = block.kind {
                // fall through to the fenced branch below
            } else if runFencedRanges.intersects(block.sourceRange) {
                continue
            }
            if let marker = MarkdownHTMLExporter.listMarker(for: block, in: nsSource) {
                flushPendingBlocks()
                let contentColumn = MarkdownListMarkerGeometry(in: nsSource, line: block.sourceRange)?.contentColumn
                    ?? (block.markupRange?.length ?? 0)
                entries.append(MarkdownHTMLExporter.ListEntry(
                    depth: listDepths.depth(of: block.markupRange),
                    marker: marker,
                    contentHTML: renderInline(in: block.contentRange),
                    orderedStart: MarkdownHTMLExporter.orderedStart(forMarkup: block.markupRange, in: nsSource),
                    startsAtRight: nestingDepth == 0 && MarkdownWritingDirection.ofFirstLetter(
                        in: nsSource, range: block.contentRange
                    ) == .rightToLeft,
                    precededByBlank: pendingBlank,
                    contentIndent: contentColumn
                ))
                pendingBlank = false
            } else if case .blank = block.kind {
                flushPendingBlocks()
                pendingBlank = true
            } else if case .quote = block.kind, !entries.isEmpty {
                flushPendingTable()
                let target = entryIndexFor(indent: MarkdownHTMLExporter.leadingWhitespace(
                    of: block.sourceRange,
                    in: nsSource
                ))
                if quoteAttachIndex >= 0 && quoteAttachIndex != target { flushPendingQuote() }
                quoteAttachIndex = target
                quoteLines.append(safeSubstring(block.contentRange))
                pendingBlank = false
            } else if case .tableHeaderRow = block.kind, !entries.isEmpty {
                flushPendingQuote()
                flushPendingTable()
                tableAttachIndex = entryIndexFor(indent: MarkdownHTMLExporter.leadingWhitespace(
                    of: block.sourceRange,
                    in: nsSource
                ))
                tableLines.append(safeSubstring(block.sourceRange))
                pendingBlank = false
            } else if case .tableSeparatorRow = block.kind, !entries.isEmpty {
                tableLines.append(safeSubstring(block.sourceRange))
                pendingBlank = false
            } else if case .tableDataRow = block.kind, !entries.isEmpty {
                tableLines.append(safeSubstring(block.sourceRange))
                pendingBlank = false
            } else if case .paragraph = block.kind, !entries.isEmpty, !isIndentedLine(block) {
                flushPendingBlocks()
                let indent = MarkdownHTMLExporter.leadingWhitespace(of: block.contentRange, in: nsSource)
                let trimmed = trimmingLeadingWhitespace(block.contentRange)
                let inline = renderInline(in: trimmed)
                let target = entryIndexFor(indent: indent)
                // A paragraph line with no blank before it, attaching to the most
                // recent item that has no children yet, is a lazy/indented
                // continuation of that item's first paragraph — merge it into the
                // item text with a soft break rather than starting a new <p>
                // (which would make the item render as loose). A blank-separated
                // paragraph keeps the existing multi-paragraph (loose) behavior.
                if !pendingBlank,
                   target == entries.count - 1,
                   entries[target].bodyContinuations.isEmpty,
                   entries[target].postChildrenContinuations.isEmpty {
                    entries[target].contentHTML += "\n" + inline
                } else {
                    attach("<p>\(inline)</p>", indent: indent)
                }
                pendingBlank = false
            } else if isIndentedLine(block), !entries.isEmpty, codeFenceOpener != nil {
                // Already accumulating a fence's body (see below): every line
                // belongs to it regardless of its own indent classification,
                // until a matching closer ends it.
                let rawLine = safeSubstring(block.sourceRange)
                codeFenceLines.append(rawLine)
                if let opener = codeFenceOpener, MarkdownParser.isFenceCloser(
                    dedent(rawLine, columns: codeFenceDedentColumns),
                    forOpener: opener
                ) {
                    flushPendingCodeFence()
                }
                pendingBlank = false
            } else if isIndentedLine(block), !entries.isEmpty {
                // An indented-code-classified line inside a list run is either
                // a list-item continuation (indent ≤ target's contentIndent+3)
                // or a real indented code block inside the item (indent ≥
                // contentIndent+4). The parser tags 4+-space-indented lines as
                // code without list-context awareness, so the exporter
                // disambiguates here. Continuations that look like a block
                // construct (`>`, fence, heading) are re-parsed through
                // `htmlBody` so a blockquote or fenced code at the item's
                // content column renders as the right element rather than
                // soft-breaking into the item text.
                let indent = MarkdownHTMLExporter.leadingWhitespace(of: block.sourceRange, in: nsSource)
                let target = entryIndexFor(indent: indent)
                // A fence is recognized relative to the item's content column,
                // matching CommonMark's top-level "≤3 columns of indentation"
                // rule rebased to the list: a fence indented ≤3 columns PAST
                // the item's content starts a real fenced code block — even
                // when that lands within `contentIndent + 4` and would
                // otherwise read as a continuation, or beyond it and would
                // otherwise read as unconditional indented code. Both those
                // per-line classifications predate any awareness of fences;
                // this check takes priority over either. `dedent` cannot
                // consume more than `contentIndent` columns, so a residual
                // indent > 3 columns past it correctly still fails
                // `fenceOpener(inLine:)`'s own ≤3 rule and falls through.
                let dedentColumns = target >= 0 ? entries[target].contentIndent : 0
                let dedented = dedent(safeSubstring(block.sourceRange), columns: dedentColumns)
                if target >= 0, let opener = MarkdownParser.fenceOpener(inLine: dedented) {
                    flushPendingBlocks()
                    codeFenceOpener = opener
                    codeFenceDedentColumns = dedentColumns
                    codeFenceAttachIndex = target
                    codeFenceLines = [safeSubstring(block.sourceRange)]
                    pendingBlank = false
                    continue
                }
                flushPendingBlocks()
                if target >= 0, indent < entries[target].contentIndent + 4 {
                    let body = safeSubstring(trimmingLeadingWhitespace(block.contentRange))
                    if indentedContinuationOpensBlock(body) {
                        let blockHTML = renderNestedBlocks(body)
                        attach(blockHTML, indent: indent)
                    } else {
                        let inline = renderInline(in: trimmingLeadingWhitespace(block.contentRange))
                        if !pendingBlank,
                           target == entries.count - 1,
                           entries[target].bodyContinuations.isEmpty,
                           entries[target].postChildrenContinuations.isEmpty {
                            entries[target].contentHTML += "\n" + inline
                        } else {
                            attach("<p>\(inline)</p>", indent: indent)
                        }
                    }
                } else {
                    let body = escapeHTML(stripCommonLeadingIndent(safeSubstring(block.contentRange)))
                    attach("<pre spellcheck=\"false\"><code>\(body)</code></pre>", indent: indent)
                }
                pendingBlank = false
            } else if case .fencedCodeBlock(let language) = block.kind, !entries.isEmpty {
                flushPendingBlocks()
                let strippedSource = stripCommonLeadingIndent(safeSubstring(block.contentRange))
                let body = escapeHTML(strippedSource)
                let codeHTML: String
                if language?.lowercased() == "math" {
                    codeHTML = "<div class=\"math math-block\">\\[\(body)\\]</div>"
                } else if language?.lowercased() == "mermaid" {
                    codeHTML = "<pre spellcheck=\"false\" class=\"mermaid\">\(body)</pre>"
                } else if let lang = language, !lang.isEmpty {
                    // Syntax-highlight like the standalone fenced-code path, so a
                    // code block nested in a list item is colored too (highlight
                    // escapes the token text itself).
                    codeHTML = "<pre spellcheck=\"false\"><code class=\"language-\(escapeAttribute(lang))\">\(MarkdownHTMLExporter.highlightedCodeHTML(strippedSource, language: lang))</code></pre>"
                } else {
                    codeHTML = "<pre spellcheck=\"false\"><code>\(body)</code></pre>"
                }
                attach(codeHTML, indent: MarkdownHTMLExporter.leadingWhitespace(of: block.sourceRange, in: nsSource))
                pendingBlank = false
            } else if case .heading(let level) = block.kind, !entries.isEmpty {
                flushPendingBlocks()
                let clamped = max(1, min(6, level))
                let inline = renderInline(in: block.contentRange)
                attach(
                    "<h\(clamped)>\(inline)</h\(clamped)>",
                    indent: MarkdownHTMLExporter.leadingWhitespace(of: block.sourceRange, in: nsSource)
                )
                pendingBlank = false
            } else if case .thematicBreak = block.kind, !entries.isEmpty {
                flushPendingBlocks()
                attach("<hr>", indent: MarkdownHTMLExporter.leadingWhitespace(of: block.sourceRange, in: nsSource))
                pendingBlank = false
            } else if case .mathBlock = block.kind, !entries.isEmpty {
                flushPendingBlocks()
                attach(
                    displayMathBlockHTML(
                        stripCommonLeadingIndent(safeSubstring(block.contentRange)),
                        location: block.sourceRange.location
                    ),
                    indent: MarkdownHTMLExporter.leadingWhitespace(of: block.sourceRange, in: nsSource)
                )
                pendingBlank = false
            } else if case .alert(let kind) = block.kind, !entries.isEmpty {
                flushPendingBlocks()
                let body = renderAlertBody(block: block)
                attach(
                    "<blockquote class=\"alert alert-\(kind.rawValue)\">\(body)</blockquote>",
                    indent: MarkdownHTMLExporter.leadingWhitespace(of: block.sourceRange, in: nsSource)
                )
                pendingBlank = false
            }
        }
        flushPendingBlocks()
        return (MarkdownHTMLExporter.renderNestedList(entries), runEnd)
    }
}

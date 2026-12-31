import AppKit
import MarkdownCore

extension MarkdownTextViewContainer {
    /// Whether the caret's line belongs to a plain prose block (paragraph or
    /// heading), the only places a plain Return should expand to a paragraph
    /// break. Parses the LIVE text (cached parse when fresh, else a fresh parse)
    /// rather than a possibly-stale last-render snapshot — otherwise, in the
    /// window between a keystroke and the debounced re-render, the caret line may
    /// fall outside the stale block extent and Return degrades to an invisible
    /// soft-break `\n` that looks like it did nothing.
    ///
    /// A fenced code block emits both an inner `.paragraph` for its content and a
    /// wrapping `.fencedCodeBlock` over the whole region, so any overlapping
    /// structural container (code, math, table, front matter, raw HTML, …) is
    /// decisive: such a line is not prose even though an inner paragraph also
    /// covers it.
    func caretIsInProseBlock(at location: Int) -> Bool {
        let source = textView.string as NSString
        guard location >= 0, location <= source.length else { return false }
        let probe = min(location, max(0, source.length - 1))
        let lineRange = source.lineRange(for: NSRange(location: probe, length: 0))
        let lineStart = lineRange.location
        // Both "| A | B |" and "A | B" need a single Return until the
        // separator confirms the table. Escaped pipes keep prose behavior.
        let lineText = source.substring(with: lineRange)
        if looksLikeTableHeader(lineText) { return false }

        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion {
            var inProse = false
            for block in document.blocks where NSLocationInRange(lineStart, block.sourceRange) {
                switch block.kind {
                case .paragraph, .heading:
                    inProse = true
                case .blank:
                    continue
                default:
                    return false
                }
            }
            return inProse
        }

        // Stale parse: the Return landed inside the render debounce while
        // typing. Re-parsing here stalled the key press for the full-document
        // parse on large files. The open-fence/math scans below are the same
        // live-text checks `returnEdit` uses (and far cheaper than that
        // parse); line-local shape checks cover the remaining non-prose block
        // kinds. Anything not provably prose keeps the default single-newline
        // Return — a benign downgrade, never a stall.
        let nsSource = textView.string as NSString
        if MarkdownBlockEditor.isInsideOpenFence(source: nsSource, before: probe) { return false }
        if MarkdownBlockEditor.isInsideOpenMathBlock(source: nsSource, before: probe) { return false }
        return lineLooksLikeProseWithoutParse(lineText: lineText, location: probe)
    }

    /// An interior pipe can start a borderless table, but a shell pipeline
    /// inside code or a link alias should not change paragraph spacing.
    private func looksLikeTableHeader(_ line: String) -> Bool {
        guard MarkdownTableLineClassifier.isTableContinuationLine(line) else { return false }
        if line.drop(while: { $0 == " " || $0 == "\t" }).first == "|" { return true }
        guard line.contains("`") || line.contains("[") || line.contains("$") else { return true }

        var inline = IndexSet()
        for span in MarkdownParser(syntaxOptions: syntaxOptions).parseInlineSpans(line) {
            switch span.kind {
            case .code, .inlineMath, .link, .image, .wikilink, .escape:
                inline.insert(integersIn: span.sourceRange.location..<NSMaxRange(span.sourceRange))
            default: continue
            }
        }
        return line.utf16.enumerated().contains { offset, unit in
            unit == 0x7C && !inline.contains(offset)
        }
    }

    /// Conservative no-parse prose test for the stale-version Return path:
    /// false for code/math contexts (last-render attributes, one keystroke
    /// stale), indented code, blank lines, and the line shapes of every
    /// non-prose block the structured Return handlers don't already own
    /// (HTML, definition descriptions, reference/footnote definitions,
    /// setext underlines, front-matter fences, list/quote markers).
    private func lineLooksLikeProseWithoutParse(lineText: String, location: Int) -> Bool {
        if caretIsInLiteralTypingContext(location) { return false }
        let trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if lineText.hasPrefix("    ") || lineText.hasPrefix("\t") { return false }
        if trimmed.hasPrefix("<") || trimmed.hasPrefix(":") { return false }
        if trimmed.hasPrefix("["), trimmed.contains("]:") { return false }
        if trimmed == "+++" { return false }
        if MarkdownParser()
            .isThematicBreakLine(MarkdownLineEndingInference.removingTrailingLineEnding(from: lineText)) { return false
        }
        if trimmed.allSatisfy({ $0 == "-" }) || trimmed.allSatisfy({ $0 == "=" }) { return false }
        if MarkdownBlockMarkerParser.blockquoteMarker(in: lineText) != nil { return false }
        if MarkdownBlockMarkerParser.unorderedListMarker(in: lineText) != nil { return false }
        if MarkdownBlockMarkerParser.orderedListMarker(in: lineText) != nil { return false }
        return true
    }
}

extension MarkdownTextViewContainer {
    /// Whether `location` sits inside a leading front-matter block. Front
    /// matter is verbatim metadata: structured Return continuations and
    /// list/task toggles must not rewrite it as Markdown. O(front-matter
    /// lines) — the block can only sit at the document's top.
    func locationIsInLeadingFrontMatter(_ location: Int) -> Bool {
        let end = MarkdownFrontMatter.leadingBlockEnd(in: textView.string as NSString)
        return end > 0 && location < end
    }
}

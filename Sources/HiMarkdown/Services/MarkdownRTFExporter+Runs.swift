import AppKit
import MarkdownExport

extension MarkdownRTFExporter.Renderer {
    /// Renders the inline content of `range` to RTF runs against the document's
    /// own source and spans. Mirrors the HTML exporter's `renderInline`: spans
    /// fully contained in `range` are emitted in order, literal text between
    /// them is escaped, and nested formatting resolves by re-parsing each span's
    /// content substring.
    func renderInline(in range: NSRange, excluding: MarkdownSpan? = nil) -> String {
        renderInline(source: nsSource, spans: spans, in: range, excluding: excluding)
    }

    /// Re-renders an isolated inline substring (a span's content) so nested
    /// formatting (`**a _b_**`) resolves, matching the HTML exporter. The
    /// substring is span-parsed fresh; rendering reuses this renderer so the
    /// shared color table and footnote-label set stay coherent.
    func renderInlineMarkdown(_ source: String) -> String {
        guard !source.isEmpty else { return "" }
        let nsSub = source as NSString
        let inlineSpans = MarkdownParser(syntaxOptions: syntaxOptions)
            .parseInlineSpans(source)
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        return renderInline(
            source: nsSub,
            spans: inlineSpans,
            in: NSRange(location: 0, length: nsSub.length),
            excluding: nil
        )
    }

    /// Core inline walk, parameterized over the `source`/`spans` pair so it
    /// serves both the document-level walk and the nested substring re-parse.
    private func renderInline(
        source: NSString, spans: [MarkdownSpan], in range: NSRange, excluding: MarkdownSpan?
    ) -> String {
        let contained = spansContained(spans, in: range, excluding: excluding)
        let ordered = topLevelSpans(contained)

        var output = String()
        var cursor = range.location
        let end = range.location + range.length

        for span in ordered {
            if span.sourceRange.location < cursor { continue }
            if span.sourceRange.location > cursor {
                let literal = NSRange(location: cursor, length: span.sourceRange.location - cursor)
                output += MarkdownRTFExporter.escapeText(substring(source, literal))
            }
            // A line starts on a new row anyway, and nothing follows the last one.
            if !span.isBreakBehindLastText(of: range, in: source) { output += renderSpan(span, source: source) }
            cursor = span.sourceRange.location + span.sourceRange.length
        }
        if cursor < end {
            let tail = NSRange(location: cursor, length: end - cursor)
            output += MarkdownRTFExporter.escapeText(substring(source, tail))
        }
        return output
    }

    /// Renders one inline span to its RTF run, dispatching on kind. Formatting
    /// is applied inside a `{…}` group so the toggle is scoped and does not leak
    /// into following runs. `source` is the string the span's ranges index into
    /// (the document, or an isolated substring during nested rendering).
    private func renderSpan(_ span: MarkdownSpan, source: NSString) -> String {
        func text(_ range: NSRange) -> String { MarkdownRTFExporter.escapeText(substring(source, range)) }
        func nested(_ range: NSRange) -> String { renderInlineMarkdown(substring(source, range)) }

        switch span.kind {
        case .strong:
            return group("\\b ", nested(span.contentRange))
        case .emphasis:
            return group("\\i ", nested(span.contentRange))
        case .strongEmphasis:
            return group("\\b\\i ", nested(span.contentRange))
        case .strikethrough:
            return group("\\strike ", nested(span.contentRange))
        case .highlight:
            // Yellow text background, matching the editor's highlight mark.
            // `\highlight` already sets the run background; `\cb` is non-standard
            // and redundant (ignored by strict readers), so it is not emitted.
            let index = colorIndex(for: NSColor.systemYellow)
            return group("\\highlight\(index) ", nested(span.contentRange))
        case .htmlUnderline:
            return group("\\ul ", nested(span.contentRange))
        case .subscriptText:
            return group("\\sub ", nested(span.contentRange))
        case .superscriptText:
            return group("\\super ", nested(span.contentRange))
        case .code:
            return monospaceRun(substring(source, span.contentRange))
        case .inlineMath:
            // No math typesetting in RTF; emit the LaTeX source as monospace.
            return monospaceRun(substring(source, span.contentRange))
        case .escape:
            // contentRange is the character following the backslash.
            return text(span.contentRange)
        case .hardLineBreak:
            return "\\line "
        case .link(let destination, _):
            let display = span.contentRange == span.sourceRange
                ? text(span.contentRange)
                : nested(span.contentRange)
            return hyperlink(destination: destination, displayRTF: display)
        case .image(let altText, let destination, _):
            // RTF image embedding from a path is out of scope; emit the alt
            // text (or destination as a fallback) so nothing is lost.
            let label = altText.isEmpty ? destination : MarkdownInlineText.visible(in: altText)
            return MarkdownRTFExporter.escapeText(label)
        case .footnoteReference(let label):
            guard definedFootnoteLabels.contains(label) else { return text(span.sourceRange) }
            return group("\\super ", MarkdownRTFExporter.escapeText(footnoteNumberText(for: label)))
        case .wikilink(_, let displayText):
            return MarkdownRTFExporter.escapeText(displayText)
        case .hashtag(let name):
            return MarkdownRTFExporter.escapeText("#" + name)
        case .emoji(let name):
            if let glyph = EmojiShortcodes.emoji(for: name.lowercased()) {
                return MarkdownRTFExporter.escapeText(glyph)
            }
            return text(span.sourceRange)
        case .ruby(let reading):
            // RTF has no ruby; render BASE then the reading in parentheses.
            return nested(span.contentRange) + MarkdownRTFExporter.escapeText(" (" + reading + ")")
        case .htmlInlineTag(let tag):
            let content = nested(span.contentRange)
            return tag == "kbd" || tag == "samp" ? group("\\f1 ", content) : content
        }
    }

    // MARK: - Run helpers

    /// Wraps `body` in `{prefix body}` so the formatting `prefix` (e.g. `\b `)
    /// applies only within the group.
    func group(_ prefix: String, _ body: String) -> String {
        "{" + prefix + body + "}"
    }

    /// A monospace run: switches to `\f1`, emits escaped text, then closes the
    /// group so the font switch is scoped to this run.
    func monospaceRun(_ text: String) -> String {
        group("\\f1 ", MarkdownRTFExporter.escapeText(text))
    }

    /// A clickable hyperlink field. `displayRTF` is already-escaped/formatted
    /// RTF for the visible link text, styled in the link color and underlined.
    /// The destination is scheme-sanitized exactly like the HTML and DOCX
    /// exporters: only a safe external scheme becomes a real `HYPERLINK` field,
    /// so a `javascript:` / `vbscript:` / non-image `data:` target (and relative
    /// paths, which can't resolve once the RTF is moved) render as styled but
    /// inert text rather than a clickable field that opens a dangerous URL.
    private func hyperlink(destination: String, displayRTF: String) -> String {
        let index = colorIndex(for: NSColor.linkColor)
        let styled = group("\\cf\(index)\\ul ", displayRTF)
        let sanitized = sanitizeURL(destination)
        guard isSafeExternalLinkScheme(sanitized) else { return styled }
        // A literal `"` would close the field's quoted `HYPERLINK "…"` argument
        // early; percent-encode it so the destination stays a single valid URL.
        let url = MarkdownRTFExporter.escapeText(sanitized.replacingOccurrences(of: "\"", with: "%22"))
        return "{\\field{\\*\\fldinst HYPERLINK \"\(url)\"}{\\fldrslt \(styled)}}"
    }

    /// Bounds-checked substring of `source` for `range`, empty when out of range.
    func substring(_ source: NSString, _ range: NSRange) -> String {
        let location = max(0, range.location)
        let length = max(0, min(range.length, source.length - location))
        guard location <= source.length, length > 0 else { return "" }
        return source.substring(with: NSRange(location: location, length: length))
    }

    /// Convenience for ranges into the document source.
    func safeSubstring(_ range: NSRange) -> String { substring(nsSource, range) }
}

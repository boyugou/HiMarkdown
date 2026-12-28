import AppKit
import Foundation
import MarkdownExport

extension MarkdownDOCXExporter {
    /// XML-escapes element text content (`&`, `<`, `>`). Tab and newline are
    /// represented structurally (`<w:tab/>`, `<w:br/>`) by callers, so a raw
    /// newline never reaches here; any that does is dropped to keep the XML valid.
    static func docxEscapeText(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.count)
        for character in XMLTextSanitizer.removingXMLIllegalControls(string) {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\r", "\n": break
            default: result.append(character)
            }
        }
        return result
    }

    /// XML-escapes an attribute value (text escapes plus `"` and `'`).
    static func docxEscapeAttribute(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.count)
        for character in XMLTextSanitizer.removingXMLIllegalControls(string) {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(character)
            }
        }
        return result
    }

    /// Inline run-property formatting accumulated down the span tree. A nested
    /// span inherits its parent's properties and adds its own.
    struct RunStyle {
        var bold = false
        var italic = false
        var strike = false
        var code = false
        var highlight = false
        var superscript = false
        var subscriptText = false
        var underline = false
        /// Applies the `Hyperlink` character style to content within a link.
        var hyperlink = false

        /// `<w:rPr>` for this style, or an empty string when no property applies.
        /// Children follow the fixed ECMA-376 `EG_RPrBase` sequence (rStyle,
        /// rFonts, b, i, strike, highlight, u, shd, vertAlign); emitting them out
        /// of order produces schema-invalid OOXML that strict consumers reject.
        var runProperties: String {
            var properties = ""
            if hyperlink { properties += "<w:rStyle w:val=\"Hyperlink\"/>" }
            if code { properties += "<w:rFonts w:ascii=\"Consolas\" w:hAnsi=\"Consolas\" w:cs=\"Consolas\"/>" }
            if bold { properties += "<w:b/>" }
            if italic { properties += "<w:i/>" }
            if strike { properties += "<w:strike/>" }
            if highlight { properties += "<w:highlight w:val=\"yellow\"/>" }
            if underline { properties += "<w:u w:val=\"single\"/>" }
            if code { properties += "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"F2F2F2\"/>" }
            // A run carries at most one vertAlign (ECMA-376 CT_RPr maxOccurs=1);
            // the flags are kept mutually exclusive at their setting sites, and
            // this else-if is the schema-valid backstop.
            if superscript {
                properties += "<w:vertAlign w:val=\"superscript\"/>"
            } else if subscriptText {
                properties += "<w:vertAlign w:val=\"subscript\"/>"
            }
            return properties.isEmpty ? "" : "<w:rPr>\(properties)</w:rPr>"
        }
    }

    /// A single `w:r` run carrying `text` with the given style. `xml:space`
    /// preserves leading/trailing spaces so word boundaries survive.
    static func run(_ text: String, style: RunStyle) -> String {
        guard !text.isEmpty else { return "" }
        return "<w:r>\(style.runProperties)<w:t xml:space=\"preserve\">\(docxEscapeText(text))</w:t></w:r>"
    }

    static func headingBookmarkName(_ id: Int) -> String {
        "HiMarkdownHeading\(id)"
    }

    static func bookmarkHyperlink(_ runs: String, to id: Int) -> String {
        guard !runs.isEmpty else { return "" }
        return "<w:hyperlink w:anchor=\"\(headingBookmarkName(id))\">\(runs)</w:hyperlink>"
    }
}

extension MarkdownDOCXExporter.DocumentBuilder {
    typealias RunStyle = MarkdownDOCXExporter.RunStyle

    /// Renders the inline content of `range` to a sequence of `w:r` runs (and
    /// `w:hyperlink` wrappers), substituting overlapping spans for their Word
    /// representation. Top-level spans are taken in source order; nested spans
    /// resolve by re-parsing the span's content so `**a _b_**` produces a
    /// bold run followed by a bold-italic run.
    func renderInlineRuns(in range: NSRange, style: RunStyle = RunStyle(), depth: Int = 0) -> String {
        let ordered = topLevelSpansContained(in: range)
        var output = ""
        var cursor = range.location
        let end = range.location + range.length
        for span in ordered {
            if span.sourceRange.location < cursor { continue }
            if span.sourceRange.location > cursor {
                let literal = NSRange(location: cursor, length: span.sourceRange.location - cursor)
                output += MarkdownDOCXExporter.run(substring(literal), style: style)
            }
            // A line starts on a new row anyway, and nothing follows the last one.
            if !span.isBreakBehindLastText(of: range, in: nsSource) {
                output += renderSpan(span, style: style, depth: depth)
            }
            cursor = NSMaxRange(span.sourceRange)
        }
        if cursor < end {
            output += MarkdownDOCXExporter.run(substring(NSRange(location: cursor, length: end - cursor)), style: style)
        }
        return output
    }

    /// Re-parses `text` as isolated inline Markdown and renders its runs, used to
    /// recover spans the document parser flattened inside a parent (nested
    /// emphasis, links in emphasis, …). Bounded by `maxNestingDepth`.
    func renderInlineString(_ text: String, style: RunStyle, depth: Int) -> String {
        guard depth < MarkdownDOCXExporter.maxNestingDepth, !text.isEmpty else {
            return MarkdownDOCXExporter.run(text, style: style)
        }
        let spans = MarkdownParser(syntaxOptions: syntaxOptions).parseInlineSpans(text)
        let child = MarkdownDOCXExporter.DocumentBuilder(
            inlineSource: text, spans: spans, syntaxOptions: syntaxOptions, parent: self
        )
        return child.renderInlineRuns(
            in: NSRange(location: 0, length: (text as NSString).length),
            style: style,
            depth: depth + 1
        )
    }

    func renderSpan(_ span: MarkdownSpan, style: RunStyle, depth: Int) -> String {
        var nested = style
        switch span.kind {
        case .strong:
            nested.bold = true
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .emphasis:
            nested.italic = true
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .strongEmphasis:
            nested.bold = true; nested.italic = true
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .strikethrough:
            nested.strike = true
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .highlight:
            nested.highlight = true
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .htmlUnderline:
            nested.underline = true
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .superscriptText:
            nested.superscript = true
            nested.subscriptText = false
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .subscriptText:
            nested.subscriptText = true
            nested.superscript = false
            return renderInlineString(substring(span.contentRange), style: nested, depth: depth)
        case .code:
            nested.code = true
            return MarkdownDOCXExporter.run(substring(span.contentRange), style: nested)
        case .escape:
            return MarkdownDOCXExporter.run(substring(span.contentRange), style: style)
        case .hardLineBreak:
            return "<w:r>\(style.runProperties)<w:br/></w:r>"
        case .inlineMath:
            // Word has no native LaTeX; emit the source verbatim in a code run so
            // the equation text survives rather than being dropped.
            nested.code = true
            return MarkdownDOCXExporter.run(substring(span.contentRange), style: nested)
        case .link(let destination, _):
            return renderLink(span: span, destination: destination, style: style, depth: depth)
        case .image(let altText, let destination, _):
            return renderImage(
                altText: MarkdownInlineText.visible(in: altText), destination: destination, style: style
            )
        case .footnoteReference(let label):
            guard let number = footnoteNumber(referredTo: label) else {
                return MarkdownDOCXExporter.run(substring(span.sourceRange), style: style)
            }
            nested.superscript = true
            nested.subscriptText = false
            return MarkdownDOCXExporter.run(String(number), style: nested)
        case .ruby(let reading):
            // Word lacks ruby; emit BASE then the reading parenthesized so the
            // annotation is not lost.
            let base = renderInlineString(substring(span.contentRange), style: style, depth: depth)
            return base + MarkdownDOCXExporter.run(" (\(reading))", style: style)
        case .htmlInlineTag(let tag):
            return renderInlineHTMLTag(tag, content: span.contentRange, style: style, depth: depth)
        case .wikilink(_, let displayText):
            return MarkdownDOCXExporter.run(displayText, style: style)
        case .hashtag:
            return MarkdownDOCXExporter.run(substring(span.sourceRange), style: style)
        case .emoji(let name):
            if let glyph = EmojiShortcodes.emoji(for: name.lowercased()) {
                return MarkdownDOCXExporter.run(glyph, style: style)
            }
            return MarkdownDOCXExporter.run(substring(span.sourceRange), style: style)
        }
    }

    private func renderInlineHTMLTag(_ tag: String, content: NSRange, style: RunStyle, depth: Int) -> String {
        var nested = style
        switch tag {
        case "kbd", "samp": nested.code = true
        case "mark": nested.highlight = true
        case "sub": nested.subscriptText = true; nested.superscript = false
        case "sup": nested.superscript = true; nested.subscriptText = false
        case "ins": nested.underline = true
        default: break
        }
        return renderInlineString(substring(content), style: nested, depth: depth)
    }

    private func renderLink(span: MarkdownSpan, destination: String, style: RunStyle, depth: Int) -> String {
        let sanitized = sanitizeURL(destination)
        // TOC labels can themselves contain links. Preserve their inline text
        // under the existing TOC link without creating a nested hyperlink.
        let bookmark = style.hyperlink ? nil : headingBookmark(forDestination: sanitized)
        let external = !style.hyperlink && bookmark == nil && isSafeExternalLinkScheme(sanitized)
        var linkStyle = style
        linkStyle.hyperlink = style.hyperlink || bookmark != nil || external
        let inner: String
        if span.contentRange == span.sourceRange {
            inner = MarkdownDOCXExporter.run(substring(span.contentRange), style: linkStyle)
        } else {
            inner = renderInlineString(substring(span.contentRange), style: linkStyle, depth: depth)
        }
        if let bookmark { return MarkdownDOCXExporter.bookmarkHyperlink(inner, to: bookmark) }
        guard external else { return inner }
        let relationshipID = addHyperlinkRelationship(target: sanitized)
        return "<w:hyperlink r:id=\"\(MarkdownDOCXExporter.docxEscapeAttribute(relationshipID))\">\(inner)</w:hyperlink>"
    }

    private func renderImage(altText: String, destination: String, style: RunStyle) -> String {
        // Embed a readable local image; otherwise fall back to the alt text so
        // the document still conveys what the image was.
        if let drawing = embedImage(destination: destination, altText: altText) {
            return drawing
        }
        let label = altText.isEmpty ? destination : altText
        var imageStyle = style
        imageStyle.italic = true
        return MarkdownDOCXExporter.run("[image: \(label)]", style: imageStyle)
    }
}

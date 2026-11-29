import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownHTMLExporter.Renderer {
    /// Emits a display-math (`$$…$$`) block as a MathJax `\[…\]` div, tagged
    /// with its equation number (matching the editor's `(n)` label) via
    /// `MarkdownEquationLabels.exportBody`. `rawBody` is the block's content,
    /// already indent-stripped at list-nested call sites.
    func displayMathBlockHTML(_ rawBody: String, location: Int) -> String {
        let tagged = MarkdownEquationLabels.exportBody(rawBody, number: equationNumberByLocation[location])
        return "<div class=\"math math-block\">\\[\(escapeHTML(tagged))\\]</div>"
    }

    /// Renders a span's content with nested inline Markdown resolved by
    /// re-parsing the isolated content substring. The document parser flattens
    /// overlapping spans (a strong span swallows a contained emphasis span), so
    /// `renderInline` over the original range would miss the inner span;
    /// re-parsing the content recovers it, enabling
    /// `**a _b_**` → `<strong>a <em>b</em></strong>`.
    ///
    /// Two known limits: same-delimiter nesting (`*a **b** c*`) still fails
    /// because the outer-delimiter regex never matches content containing its
    /// own delimiter, so there is no outer span to recurse from; and
    /// reference-style links inside the content do not resolve, as the re-parse
    /// does not carry the document's reference definitions. Inline links and
    /// all other inline syntax nest correctly.
    func renderNestedContent(_ range: NSRange, suppressLinks: Bool) -> String {
        MarkdownHTMLExporter.renderInlineMarkdown(
            safeSubstring(range),
            syntaxOptions: syntaxOptions,
            suppressLinks: suppressLinks,
            definedFootnoteLabels: definedFootnoteLabels
        )
    }

    /// Renders a single inline span to its HTML representation, dispatching on
    /// span kind. Most cases recurse through `renderNestedContent` so nested
    /// formatting resolves; link rendering also honors `suppressLinks` (set
    /// while rendering link text) so a link inside a link drops the wrapper.
    func renderSpan(_ span: MarkdownSpan) -> String {
        switch span.kind {
        case .strong:
            return "<strong>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</strong>"
        case .emphasis:
            return "<em>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</em>"
        case .strongEmphasis:
            return "<em><strong>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</strong></em>"
        case .code:
            return "<code spellcheck=\"false\">\(escapeHTML(safeSubstring(span.contentRange)))</code>"
        case .strikethrough:
            return "<del>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</del>"
        case .link(let destination, let title):
            // An autolink's text is the literal URI and must NOT be re-parsed as
            // Markdown (CommonMark 6.5): a bare URL has contentRange ==
            // sourceRange, and an angle-bracket autolink (`<scheme:…>`) opens
            // with `<` but its contentRange is the inner URI (so the equality
            // check alone misses it, letting `*`/`_`/`~~` inside e.g. an `ftp:`
            // URI wrongly become emphasis). Render both as escaped literal.
            // `[**text**](url)` (content ⊊ source, opening `[`) still recurses to
            // resolve nested formatting, with `suppressLinks` so a link or
            // autolink in the text does not produce an invalid nested `<a>`.
            let isAutolinkText = span.contentRange == span.sourceRange
                || (span.openingMarkupRange.length == 1 && safeSubstring(span.openingMarkupRange) == "<")
            let inner = isAutolinkText
                ? escapeHTML(safeSubstring(span.contentRange))
                : renderNestedContent(span.contentRange, suppressLinks: true)
            // CommonMark forbids links inside links: when already inside one,
            // drop the wrapper and keep only the text.
            guard !suppressLinks else { return inner }
            let titleAttribute = title.map { " title=\"\(escapeAttribute($0))\"" } ?? ""
            return "<a href=\"\(escapeAttribute(sanitizeURL(destination)))\"\(titleAttribute)>\(inner)</a>"
        case .image(let altText, let destination, let title):
            let titleAttribute = title.map { " title=\"\(escapeAttribute($0))\"" } ?? ""
            return "<img src=\"\(escapeAttribute(sanitizeURL(destination)))\" alt=\"\(escapeAttribute(altText))\"\(titleAttribute)>"
        case .hardLineBreak:
            return "<br>"
        case .escape:
            // contentRange is the character following the backslash.
            return escapeHTML(safeSubstring(span.contentRange))
        case .highlight:
            return "<mark>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</mark>"
        case .footnoteReference(let label):
            // Undefined references render as literal `[^label]` rather than a
            // dangling `<sup>` link — matches the common footnote extension.
            guard definedFootnoteLabels.contains(label) else {
                return escapeHTML(safeSubstring(span.sourceRange))
            }
            let safe = escapeAttribute(label)
            // A label referenced twice must not repeat the id (invalid HTML);
            // later occurrences get -2, -3, … . The definition's backlink
            // targets the first.
            let occurrence = (footnoteReferenceCounts[label] ?? 0) + 1
            footnoteReferenceCounts[label] = occurrence
            let id = occurrence == 1 ? "fnref-\(safe)" : "fnref-\(safe)-\(occurrence)"
            return "<sup id=\"\(id)\"><a href=\"#fn-\(safe)\">\(escapeHTML(label))</a></sup>"
        case .subscriptText:
            return "<sub>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</sub>"
        case .superscriptText:
            return "<sup>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</sup>"
        case .inlineMath:
            let rawMath = safeSubstring(span.contentRange)
            // `\ref{key}` / `\eqref{key}` resolve to the referenced equation's
            // number ("1" / "(1)"), matching the editor, instead of rendering the
            // command literally. Emitted as plain text so neither MathJax nor the
            // SVG pre-renderer tries to typeset it.
            if let resolved = MarkdownEquationLabels.resolvedReference(latex: rawMath, numbers: equationNumbersByLabel) {
                return "<span class=\"math math-ref\">\(escapeHTML(resolved))</span>"
            }
            let body = escapeHTML(rawMath)
            // `\[…\]` is LaTeX display math: emit with display delimiters and
            // the block class so MathJax centers it. `$…$` and `\(…\)` stay
            // inline. (Both forms remain inside a `<span>` for valid inline HTML.)
            if safeSubstring(span.openingMarkupRange).hasPrefix("\\[") {
                return "<span class=\"math math-block\">\\[\(body)\\]</span>"
            }
            return "<span class=\"math math-inline\">\\(\(body)\\)</span>"
        case .htmlUnderline:
            return "<u>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</u>"
        case .ruby(let reading):
            // BASE recurses so nested inline formatting resolves; READING is
            // plain annotation text, escaped. The element round-trips back to
            // the same `<ruby>…<rt>…</rt></ruby>` source the parser accepts.
            return "<ruby>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))<rt>\(escapeHTML(reading))</rt></ruby>"
        case .htmlInlineTag(let tag):
            // `tag` comes from the parser's allow-list, so emitting it verbatim
            // is safe; its content is rendered as inline Markdown (nested
            // formatting resolves via the recursive renderer).
            return "<\(tag)>\(renderNestedContent(span.contentRange, suppressLinks: suppressLinks))</\(tag)>"
        case .wikilink(let target, let displayText):
            // Route through sanitizeURL like .link/.image: the wikilink target
            // can carry a scheme (e.g. `[[javascript:alert(1)]]`), and
            // wikilinkHref only appends `.html`, so without sanitizing the href
            // would execute in the JS-enabled export WKWebView. sanitizeURL
            // passes relative `Page.html` paths through unchanged.
            let href = sanitizeURL(MarkdownHTMLExporter.wikilinkHref(from: target))
            return "<a class=\"wikilink\" href=\"\(escapeAttribute(href))\">\(escapeHTML(displayText))</a>"
        case .hashtag(let name):
            // A styled span, not a link: a single exported document has no
            // tag-index target, so a `#tag-…` anchor would be a dead link.
            return "<span class=\"hashtag\">#\(escapeHTML(name))</span>"
        case .emoji(let name):
            if let glyph = EmojiShortcodes.emoji(for: name.lowercased()) {
                return escapeHTML(glyph)
            }
            return escapeHTML(safeSubstring(span.sourceRange))
        }
    }
}

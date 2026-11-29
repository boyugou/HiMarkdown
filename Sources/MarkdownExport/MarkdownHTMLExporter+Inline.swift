import Foundation
import MarkdownCore

extension MarkdownHTMLExporter {
    /// Renders a standalone snippet's inline Markdown to HTML, with no block
    /// wrapping. Used for table cells, which carry inline formatting (bold,
    /// code, links, …) but are not block containers. Literal text is escaped and
    /// inline spans are rendered; any block-level syntax in the snippet is left
    /// as inline text.
    static func renderInlineMarkdown(
        _ text: String,
        syntaxOptions: MarkdownSyntaxOptions,
        suppressLinks: Bool = false,
        definedFootnoteLabels: Set<String> = []
    ) -> String {
        guard !text.isEmpty else { return "" }
        // Fast path: content with no character that can start any inline span
        // bypasses the full parser and renders with entity-preserving escape.
        // Cuts export time on realistic documents by an order of magnitude —
        // the recursive-reparse path is hit thousands of times across spans
        // inside links/strong/em/etc. that contain only plain text.
        let hasInlineTrigger = text.contains { c in
            switch c {
            case "*", "_", "~", "=", "^", "$", "[", "]", "<", ">",
                 "(", ")", "|", "!", "#", ":", "\\", "`", "&":
                return true
            default:
                return false
            }
        }
        // A bare email (`@`) or `www.` autolink carries no inline-markup trigger
        // character, so the literal fast-path would skip the autolink passes and
        // a blockquote/cell would render the URL as plain text — diverging from
        // the same prose at top level. Detect those two shapes (cheaply, and
        // only when autolinking is enabled) so they still link.
        if !hasInlineTrigger, !(syntaxOptions.autolinks && mayContainBareAutolink(text)) {
            return escapeHTMLText(text)
        }
        // Inline-only parse: callers (table cells, alert bodies, heading
        // content, link text, …) always pass inline content, so the block
        // parser's work is wasted. Bypass it via `parseInlineSpans`.
        //
        // The inline content is a single logical paragraph: a soft line break
        // inside it joins for emphasis pairing (a blockquote's inner source
        // reaches here as `a\nb` after `>` stripping). `multiLineInlineEmphasisSpans`
        // recovers cross-line spans the single-line pass forbids; they sit
        // top-level over any single-line span they contain, which `renderInline`
        // resolves by recursing into the content.
        let parser = MarkdownParser(syntaxOptions: syntaxOptions)
        let spans = (parser.parseInlineSpans(text) + parser.multiLineInlineEmphasisSpans(text))
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        let renderer = Renderer(
            source: text,
            spans: spans,
            syntaxOptions: syntaxOptions,
            suppressLinks: suppressLinks
        )
        // Carry the parent document's footnote-definition set so a reference
        // inside a recursively-rendered snippet (table cell, alert body, link
        // text, …) resolves rather than rendering as literal `[^…]`.
        renderer.definedFootnoteLabels = definedFootnoteLabels
        return renderer.renderInline(in: NSRange(location: 0, length: (text as NSString).length))
    }

    /// Whether `text` might contain a bare email or `www.` autolink — the two
    /// extended autolink shapes whose start characters are absent from the inline
    /// fast-path's trigger set.
    private static func mayContainBareAutolink(_ text: String) -> Bool {
        text.contains("@") || text.range(of: "www.", options: .caseInsensitive) != nil
    }
}

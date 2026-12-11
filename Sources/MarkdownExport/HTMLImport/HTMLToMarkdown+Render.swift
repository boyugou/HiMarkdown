import Foundation

/// Walks an `HTMLNode` tree and emits Markdown. Block elements become
/// blank-line-separated blocks; inline elements become inline Markdown spans.
/// Runs of HTML whitespace collapse to a single space (matching browser
/// rendering); `<br>` becomes a hard line break that survives that collapse.
final class HTMLMarkdownRenderer {
    var containsTable = false

    /// Sentinel for a `<br>` hard break, inserted during inline assembly so it
    /// is not mangled by whitespace collapsing, then expanded at finalization.
    static let hardBreak = "\u{2}"

    private static let blockElements: Set<String> = [
        "html", "body", "p", "div", "section", "article", "header", "footer", "main", "aside",
        "ul", "ol", "blockquote", "pre", "hr", "table", "figure", "figcaption",
        "details", "summary", "dl",
        "h1", "h2", "h3", "h4", "h5", "h6"
    ]

    func render(_ nodes: [HTMLNode]) -> String {
        renderBlocks(nodes).joined(separator: "\n\n")
    }

    // MARK: - Block level

    func renderBlocks(_ nodes: [HTMLNode]) -> [String] {
        var blocks: [String] = []
        var inlineRun: [HTMLNode] = []

        func flushInline() {
            defer { inlineRun = [] }
            let paragraph = finalizeParagraph(renderInline(inlineRun))
            if !paragraph.isEmpty { blocks.append(paragraph) }
        }

        for node in nodes {
            if isBlock(node) {
                flushInline()
                blocks.append(contentsOf: renderBlock(node))
            } else {
                inlineRun.append(node)
            }
        }
        flushInline()
        return blocks
    }

    private func isBlock(_ node: HTMLNode) -> Bool {
        if case let .element(name, _, _) = node { return Self.blockElements.contains(name) }
        return false
    }

    private func renderBlock(_ node: HTMLNode) -> [String] {
        guard case let .element(name, attributes, children) = node else { return [] }
        switch name {
        case "html", "body":
            // Clipboard HTML can include a document envelope. Its children
            // must still render in block context, just like a bare fragment.
            return renderBlocks(children)
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(name.dropFirst())) ?? 1
            let text = finalizeParagraph(
                renderInline(children),
                hardBreaksAsSpace: true,
                escapeBlockMarkers: false
            )
            return text.isEmpty ? [] : [String(repeating: "#", count: level) + " " + text]
        case "hr":
            return ["---"]
        case "pre":
            return [renderCodeBlock(children, preAttributes: attributes)]
        case "blockquote":
            return [renderBlockquote(children)]
        case "ul":
            return [renderList(children, ordered: false, start: 1)]
        case "ol":
            let start = attributes["start"].flatMap { Int($0) } ?? 1
            return [renderList(children, ordered: true, start: start)]
        case "table":
            return renderTable(children)
        case "dl":
            return [renderDefinitionList(children)]
        default:
            // div / section / figure / p / other transparent containers.
            let blocks = renderBlocks(children)
            // A single inline paragraph can inherit bold/italic/underline
            // encoded in the wrapper's `style` attribute — Google Docs often
            // emits "headings" as `<p style="font-weight:bold">…</p>`. Multi-
            // block containers stay as-is so a `<div>` around several paragraphs
            // isn't spuriously wrapped.
            guard blocks.count == 1, let single = blocks.first else { return blocks }
            // Only wrap an inline-derived paragraph. A structured single child
            // (list, table, blockquote, fenced code) must not be wrapped:
            // emphasis/highlight delimiters around a multi-line block don't
            // parse and corrupt the structure (e.g. `==- a\n- b==`).
            let hasStructuredChild = children.contains { node in
                guard case let .element(childName, _, _) = node else { return false }
                return Self.blockElements.contains(childName) && childName != "p"
            }
            guard !hasStructuredChild else { return blocks }
            return [emphasisWrap(single, attributes: attributes)]
        }
    }

    private func renderBlockquote(_ children: [HTMLNode]) -> String {
        let inner = renderBlocks(children).joined(separator: "\n\n")
        return inner
            .components(separatedBy: "\n")
            .map { $0.isEmpty ? ">" : "> " + $0 }
            .joined(separator: "\n")
    }

    // MARK: - Inline level

    func renderInline(_ nodes: [HTMLNode]) -> String {
        // Block-level siblings flattened into an inline context (e.g. `<p>`s or
        // `<li>`s inside a table cell, which can hold no block structure) would
        // otherwise concatenate with no separator and merge words ("a"+"b" ->
        // "ab"). Insert a single space at each block boundary so the text stays
        // word-separated; purely inline runs are unaffected.
        var result = ""
        var previousWasBlock = false
        for node in nodes {
            let piece = renderInlineNode(node)
            guard !piece.isEmpty else { continue }
            let nodeIsBlock = isInlineFlattenedBlock(node)
            if !result.isEmpty, nodeIsBlock || previousWasBlock,
               !result.hasSuffix(" "), !piece.hasPrefix(" ") {
                result += " "
            }
            result += piece
            previousWasBlock = nodeIsBlock
        }
        return result
    }

    /// Block-level (or list/table-row) elements that, when flattened into an
    /// inline context, should be space-separated from their siblings. Extends
    /// `blockElements` with the item-level tags it omits.
    private func isInlineFlattenedBlock(_ node: HTMLNode) -> Bool {
        guard case let .element(name, _, _) = node else { return false }
        return Self.blockElements.contains(name) || ["li", "tr", "dt", "dd"].contains(name)
    }

    private func renderInlineNode(_ node: HTMLNode) -> String {
        switch node {
        case let .text(value):
            return escapeInlineText(collapseWhitespace(value))
        case let .element(name, attributes, children):
            return renderInlineElement(name: name, attributes: attributes, children: children)
        }
    }

    private func renderInlineElement(name: String, attributes: [String: String], children: [HTMLNode]) -> String {
        switch name {
        case "head", "title", "script", "style":
            return ""
        case "br":
            return Self.hardBreak
        case "strong", "b":
            return wrap(renderInline(children), with: "**")
        case "em", "i":
            return wrap(renderInline(children), with: "*")
        case "del", "s", "strike":
            return wrap(renderInline(children), with: "~~")
        case "mark":
            return wrap(renderInline(children), with: "==")
        case "code":
            return renderInlineCode(rawText(children))
        case "sup":
            return renderScriptSpan(children, delimiter: "^", htmlTag: "sup")
        case "sub":
            return renderScriptSpan(children, delimiter: "~", htmlTag: "sub")
        case "cite", "var":
            // Browsers render <cite>/<var> as italic by convention; the
            // markdown equivalent is the same as <em>.
            return wrap(renderInline(children), with: "*")
        case "q":
            // <q> is an inline quotation; browsers add quotation marks. Emit
            // ASCII double quotes so the round-trip stays unambiguous.
            let inner = renderInline(children)
            return inner.isEmpty ? inner : "\"\(inner)\""
        case "kbd", "ins", "samp", "u":
            // Tags the native parser preserves via its inline HTML allow-list;
            // round-trip them as raw HTML so the rendered styling survives.
            return "<\(name)>\(renderInline(children))</\(name)>"
        case "ruby":
            return renderRuby(children)
        case "a":
            return renderAnchor(href: attributes["href"], title: attributes["title"], children: children)
        case "img":
            return renderImage(attributes: attributes)
        case "wbr":
            return ""
        default:
            // span / font / div-like / other: transparent except when the
            // `style` attribute encodes bold / italic / underline (Google Docs,
            // Notion, and similar editors emit weight/style via inline CSS
            // instead of <strong>/<em>/<u>).
            return wrappedByInlineStyle(attributes: attributes, children: children)
        }
    }

    private func wrappedByInlineStyle(attributes: [String: String], children: [HTMLNode]) -> String {
        emphasisWrap(renderInline(children), attributes: attributes)
    }

    /// Applies the emphasis hinted by an element's `style` attribute (bold /
    /// italic / underline) to already-rendered Markdown text. Shared between
    /// the inline-element default case and the block container default so a
    /// `<span style="font-weight:bold">` and a `<p style="font-weight:bold">`
    /// produce equivalent emphasis.
    /// Whether a converted `href`/`src` carries a scheme that must not become a
    /// live Markdown destination. Anchor and image conversion share this so a
    /// pasted `data:` link and a `javascript:` image are rejected identically.
    /// Leading control/space characters a browser would strip are dropped and the
    /// scheme is matched case-insensitively, so `JavaScript:` and `\tdata:` are
    /// caught too.
    static func hasUnsafeConvertedScheme(_ url: String) -> Bool {
        var trimmed = url
        while let first = trimmed.unicodeScalars.first, first.value <= 0x20 {
            trimmed.removeFirst()
        }
        let lower = trimmed.lowercased()
        return lower.hasPrefix("javascript:") || lower.hasPrefix("vbscript:") || lower.hasPrefix("data:")
    }

    private func renderAnchor(href: String?, title: String?, children: [HTMLNode]) -> String {
        let text = renderInline(children)
        guard let href, !href.isEmpty, !href.hasPrefix("#"), !Self.hasUnsafeConvertedScheme(href) else {
            return text
        }
        let label = text.trimmingCharacters(in: .whitespaces).isEmpty ? href : text
        return "[\(label)](\(destinationWithTitle(href, title: title)))"
    }

    private func renderImage(attributes: [String: String]) -> String {
        guard let src = attributes["src"], !src.isEmpty, !Self.hasUnsafeConvertedScheme(src) else { return "" }
        // Escape the alt like any inline text so a `]` (or other markup) in it
        // can't close the image label early, matching the anchor-label path.
        let alt = escapeInlineText(attributes["alt"] ?? "")
        return "![\(alt)](\(destinationWithTitle(src, title: attributes["title"])))"
    }

    /// Renders an inline `<sup>`/`<sub>` as the Markdown caret/tilde span when
    /// the content has no whitespace or markdown-significant characters; falls
    /// back to the raw HTML tag so the round-trip survives complex content.
    private func renderScriptSpan(_ children: [HTMLNode], delimiter: String, htmlTag: String) -> String {
        let inline = renderInline(children)
        let canUseMarkdownSyntax = !inline.isEmpty
            && !inline.contains(where: { $0.isWhitespace })
            && !inline.contains(delimiter)
        if canUseMarkdownSyntax {
            return "\(delimiter)\(inline)\(delimiter)"
        }
        return "<\(htmlTag)>\(inline)</\(htmlTag)>"
    }

    /// Appends a quoted Markdown link/image title to the destination when one
    /// is present. CommonMark accepts `"…"`, `'…'`, or `(…)` as delimiters;
    /// we pick the first one whose character does not appear in the title so
    /// the title round-trips without needing parser-side escape handling.
    private func destinationWithTitle(_ url: String, title: String?) -> String {
        let dest = linkDestination(url)
        guard let title, !title.isEmpty else { return dest }
        if !title.contains("\"") {
            return "\(dest) \"\(title)\""
        }
        if !title.contains("'") {
            return "\(dest) '\(title)'"
        }
        if !title.contains(")") {
            return "\(dest) (\(title))"
        }
        // Title is hostile to every delimiter; backslash-escape inside `"…"` and
        // hope the destination parser tolerates it — better than dropping it.
        let escaped = title.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\(dest) \"\(escaped)\""
    }

    private func renderInlineCode(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        if !text.contains("`") { return "`\(text)`" }
        // Choose a backtick fence longer than the longest run inside, padding
        // with spaces so leading/trailing backticks stay literal.
        var longest = 0, current = 0
        for char in text {
            current = char == "`" ? current + 1 : 0
            longest = max(longest, current)
        }
        let fence = String(repeating: "`", count: longest + 1)
        return "\(fence) \(text) \(fence)"
    }

    func wrap(_ inner: String, with delimiter: String) -> String {
        let trimmed = inner.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return inner }
        // Keep the delimiters hugging the content; preserve outer spacing.
        let leading = inner.prefix { $0 == " " }
        let trailing = inner.reversed().prefix { $0 == " " }.reversed()
        return String(leading) + delimiter + trimmed + delimiter + String(trailing)
    }

    private func linkDestination(_ url: String) -> String {
        // A space, or any parenthesis, forces the pointy-bracket form: the
        // editor's bare-destination parser balances parens, so a lone unbalanced
        // `(` (no matching `)`) makes it reject the whole link on re-parse.
        guard url.contains(" ") || url.contains(")") || url.contains("(") else { return url }
        // A CommonMark pointy-bracket destination terminates at the first
        // unescaped `>` (and forbids an unescaped `<`); this editor's own
        // `linkDestinationAndTitle` finds the closer via `firstIndex(of: ">")`
        // with no escape handling, so an embedded `<`/`>` would split the URL on
        // re-parse. Percent-encode them — not a backslash escape, which the
        // editor's parser would not round-trip.
        let escaped = url
            .replacingOccurrences(of: "<", with: "%3C")
            .replacingOccurrences(of: ">", with: "%3E")
        return "<\(escaped)>"
    }

}

import Foundation
import MarkdownCore

extension MarkdownHTMLExporter {
    /// True when the document has block math (`$$`), a `math` code fence, or —
    /// with inline math enabled — an inline `$…$` span. Used to inject MathJax
    /// only when needed so math-free exports stay offline and free of
    /// third-party scripts.
    static func documentContainsMath(_ source: String, syntaxOptions: MarkdownSyntaxOptions) -> Bool {
        documentContainsMath(parsed: MarkdownParser(syntaxOptions: syntaxOptions).parse(source))
    }

    /// Math-presence check over an already-parsed document, so a caller that
    /// holds a parse (e.g. `htmlDocument`) need not re-parse the source.
    static func documentContainsMath(parsed: ParsedMarkdown) -> Bool {
        if parsed.blocks.contains(where: { block in
            if block.kind == .mathBlock { return true }
            if case let .fencedCodeBlock(language) = block.kind { return language?.lowercased() == "math" }
            return false
        }) {
            return true
        }
        return parsed.spans.contains { $0.kind == .inlineMath }
    }

    /// The rules MathJax's own stylesheet has for the lines of a table inside a
    /// formula. Without them the lines have no width.
    static let mathCSS = """
    .math svg [data-line], .math svg [data-frame] { stroke-width: 70px; fill: none; }
    .math svg .mjx-dashed { stroke-dasharray: 140; }
    .math svg .mjx-dotted { stroke-dasharray: 0, 140; stroke-linecap: round; }
    """

    /// Diagrams are drawn for a light page. Their lines would hardly show on a dark one.
    public static let diagramOnDarkCSS = ".mermaid-svg { background: #f6f8fa; border-radius: 6px; padding: 1em; }"

    /// MathJax loader injected into <head> for documents that contain math.
    /// Configured for the `\(…\)` / `\[…\]` delimiters the renderer emits. Sets
    /// `window.__mathRequired = true` synchronously and `window.__mathReady` on
    /// typeset completion so PNG/PDF exporters can wait for the async render
    /// rather than snapshotting raw `\(…\)` source on `didFinish`.
    public static let mathJaxHead = """

    <script>
    window.__mathRequired = true;
    window.MathJax = {
        tex: { inlineMath: [["\\\\(", "\\\\)"]], displayMath: [["\\\\[", "\\\\]"]] },
        startup: { pageReady: () => MathJax.startup.defaultPageReady().then(() => { window.__mathReady = true; }) }
    };
    </script>
    <script async src="https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-mml-chtml.js"></script>
    """
}

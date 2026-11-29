import Foundation
import MarkdownCore

extension MarkdownHTMLExporter {
    /// True when the document has a fenced code block tagged `mermaid`. Used to
    /// inject the Mermaid loader only when needed, so diagram-free exports stay
    /// free of the extra script.
    static func documentContainsMermaid(_ source: String, syntaxOptions: MarkdownSyntaxOptions) -> Bool {
        documentContainsMermaid(parsed: MarkdownParser(syntaxOptions: syntaxOptions).parse(source))
    }

    /// Mermaid-presence check over an already-parsed document, so a caller that
    /// holds a parse (e.g. `htmlDocument`) need not re-parse the source.
    static func documentContainsMermaid(parsed: ParsedMarkdown) -> Bool {
        parsed.blocks.contains { block in
            if case let .fencedCodeBlock(language) = block.kind {
                return language?.lowercased() == "mermaid"
            }
            return false
        }
    }

    /// Mermaid loader injected into <head> for documents with a `mermaid` block.
    /// Mermaid renders the editor's in-editor fallback (a `mermaid` code block)
    /// as a diagram in the browser, where a real DOM is available — the native
    /// editor cannot render Mermaid without one.
    /// Sets `window.__mermaidRequired = true` and `window.__mermaidReady` after
    /// `mermaid.run()` resolves so PNG/PDF exporters can wait for the async
    /// render before snapshotting. The flag is set even on render error so the
    /// exporter's readiness wait doesn't stall the full timeout when a CDN load
    /// or a malformed diagram throws.
    public static let mermaidHead = """

        <script type="module">
        window.__mermaidRequired = true;
        import("https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.esm.min.mjs")
            .then(({default: mermaid}) => {
                mermaid.initialize({ startOnLoad: false });
                return mermaid.run();
            })
            .finally(() => { window.__mermaidReady = true; });
        </script>
        """
}

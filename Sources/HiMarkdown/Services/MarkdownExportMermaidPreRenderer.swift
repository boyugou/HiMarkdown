import Foundation
import MarkdownExport

/// Substitutes each `<pre class="mermaid">…</pre>` block in exported HTML with an
/// inline `<svg>` rendered offline through `MermaidDiagramRenderer` (the same
/// offscreen-WebKit path the editor uses). Lets HTML / PNG / PDF export render
/// diagrams without loading Mermaid from a CDN and without the async-render race
/// the CDN path otherwise depends on. Blocks that fail to render are left as the
/// original `<pre>` so the CDN loader in `<head>` can still serve as an online
/// fallback.
@MainActor
enum MarkdownExportMermaidPreRenderer {
    static func substitutingMermaid(
        in html: String,
        source: String,
        syntaxOptions: MarkdownSyntaxOptions
    ) async -> String {
        await substitutingMermaid(
            in: html,
            source: source,
            parsed: MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        )
    }

    /// Pre-renders diagrams using an already-parsed document, so the
    /// self-contained export path reuses one parse across `htmlDocument` and
    /// both pre-renderers rather than re-parsing the source per stage.
    static func substitutingMermaid(
        in html: String,
        source: String,
        parsed: ParsedMarkdown
    ) async -> String {
        let ns = source as NSString
        var result = html

        for block in parsed.blocks {
            guard case let .fencedCodeBlock(language) = block.kind,
                  language?.lowercased() == "mermaid" else { continue }
            let diagram = block.fencedCodeText(in: ns)
            guard let svg = await MermaidDiagramRenderer.shared.svg(for: diagram, theme: .light) else { continue }
            // A distinct class (not `mermaid`) so that if some blocks fail to
            // pre-render and the CDN loader stays as a fallback, `mermaid.run()`
            // doesn't reprocess an element that already holds rendered SVG.
            let replacement = "<div class=\"mermaid-svg\">\(svg)</div>"
            let needle = "<pre spellcheck=\"false\" class=\"mermaid\">\(escapeHTML(diagram))</pre>"
            result = result.replacingOccurrences(of: needle, with: replacement)
        }
        return result
    }
}

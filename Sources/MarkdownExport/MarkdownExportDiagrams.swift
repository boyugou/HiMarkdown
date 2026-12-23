import Foundation
import MarkdownCore
import MarkdownRender

/// Puts the drawn diagrams into an exported page as inline SVG, so that it needs neither Mermaid nor
/// a network. A diagram with a mistake keeps its source.
@MainActor
public enum MarkdownExportDiagrams {
    public static func substitutingDiagrams(
        in html: String, source: String, parsed: ParsedMarkdown, look: DiagramLook, renderer: DiagramRenderer
    ) async -> String {
        var result = html
        for block in parsed.blocks {
            guard case let .fencedCodeBlock(language) = block.kind,
                  language?.lowercased() == "mermaid" else { continue }
            let text = block.fencedCodeText(in: source as NSString)
            guard let diagram = await renderer.diagram(for: text, look: look) else { continue }
            result = result.replacingOccurrences(
                of: "<pre spellcheck=\"false\" class=\"mermaid\">\(escapeHTML(text))</pre>",
                with: "<div class=\"mermaid-svg\">\(diagram.svg)</div>"
            )
        }
        return result
    }
}

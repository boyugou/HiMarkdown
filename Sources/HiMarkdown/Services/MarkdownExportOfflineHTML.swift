import Foundation
import MarkdownCore
import MarkdownExport

/// Prepares exported HTML for a WebView that must stay offline: PDF, PNG, and
/// print. Math and diagrams are rendered to inline SVG by the bundled renderers,
/// then the CDN loaders are removed. Leaving them in made every export of a
/// math or diagram document fetch and run script from a third-party host inside
/// a JavaScript-enabled view holding the whole document, and made an offline
/// export wait out the readiness timeout for a typesetter that could not load.
@MainActor
enum MarkdownExportOfflineHTML {
    static func prepared(baseHTML: String, source: String, parsed: ParsedMarkdown) async -> String {
        let mathHTML = MarkdownExportMathPreRenderer.substitutingMath(in: baseHTML, source: source, parsed: parsed)
        let mermaidHTML = await MarkdownExportMermaidPreRenderer.substitutingMermaid(
            in: mathHTML, source: source, parsed: parsed
        )
        return removingRemoteLoaders(from: mermaidHTML)
    }

    static func removingRemoteLoaders(from html: String) -> String {
        html
            .replacingOccurrences(of: MarkdownHTMLExporter.mathJaxHead, with: "")
            .replacingOccurrences(of: MarkdownHTMLExporter.mermaidHead, with: "")
    }
}

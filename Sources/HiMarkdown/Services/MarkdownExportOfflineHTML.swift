import Foundation
import MarkdownCore
import MarkdownExport
import MarkdownRender

/// Prepares exported HTML for a WebView that must stay offline: PDF, PNG, and
/// print. Math and diagrams are rendered to inline SVG by the bundled renderers,
/// then the CDN loader is removed. Leaving it in made every export of a
/// math or diagram document fetch and run script from a third-party host inside
/// a JavaScript-enabled view holding the whole document, and made an offline
/// export wait out the readiness timeout for a typesetter that could not load.
@MainActor
enum MarkdownExportOfflineHTML {
    static func prepared(
        baseHTML: String, source: String, parsed: ParsedMarkdown, diagramLook: DiagramLook
    ) async -> String {
        let mathHTML = MarkdownExportMathPreRenderer.substitutingMath(in: baseHTML, source: source, parsed: parsed)
        let html = await MarkdownExportDiagrams.substitutingDiagrams(
            in: mathHTML, source: source, parsed: parsed, look: diagramLook, renderer: .shared
        )
        return removingRemoteLoaders(from: html)
    }

    static func removingRemoteLoaders(from html: String) -> String {
        html.replacingOccurrences(of: MarkdownHTMLExporter.mathJaxHead, with: "")
    }
}

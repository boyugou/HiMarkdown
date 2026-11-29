import Foundation
import MarkdownCore
import MarkdownRender

/// Builds the self-contained HTML the macOS Quick Look preview extension hands
/// back to the system to render for a `.md` file. It reuses the export pipeline
/// verbatim: `MarkdownHTMLExporter.htmlDocument` for the styled document,
/// `MarkdownExportMathPreRenderer` to inline math as offline SVG, and
/// `MarkdownExportImageInliner` to embed the document's local images as
/// `data:` URIs.
///
/// The result references no network resources: math is pre-rendered to SVG and
/// its now-dead CDN loader is stripped, images are inlined, and the Mermaid CDN
/// loader is dropped (diagram sources fall back to their styled code-fence
/// text, since pre-rendering a diagram needs an offscreen WebView run loop the
/// short-lived extension does not host). Main-actor confined because the math
/// pre-renderer owns a non-thread-safe `JSContext`.
@MainActor
public enum QuickLookPreviewHTML {
    public static func selfContainedHTML(
        source: String,
        title: String?,
        fileURL: URL?,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> String {
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
        // No custom theme CSS: the extension has no access to the app's
        // preference store, so it renders with the exporter's default styles.
        let baseHTML = MarkdownHTMLExporter.htmlDocument(
            from: source,
            title: title,
            parsed: parsed,
            syntaxOptions: syntaxOptions
        )

        var html = MarkdownExportMathPreRenderer.substitutingMath(in: baseHTML, source: source, parsed: parsed)

        // Drop the CDN loaders once nothing depends on them, so the preview is
        // fully offline. Math that failed to pre-render keeps its `\(…\)` markup,
        // in which case the loader stays as a (best-effort) fallback.
        let hasUninlinedMath = html.contains(#"math-block">\["#)
            || html.contains(#"math-inline">\("#)
            || html.contains(#"math-block">\("#)
        if !hasUninlinedMath {
            html = html.replacingOccurrences(of: MarkdownHTMLExporter.mathJaxHead, with: "")
        }
        // Mermaid is not pre-rendered here; strip its loader unconditionally so
        // the preview never reaches for the network, leaving the diagram source
        // as styled preformatted text.
        html = html.replacingOccurrences(of: MarkdownHTMLExporter.mermaidHead, with: "")

        let imageBaseURL = fileURL?.deletingLastPathComponent()
        return MarkdownExportImageInliner.inlineLocalImages(
            in: html,
            imageBaseURL: imageBaseURL,
            imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL)
        )
    }
}

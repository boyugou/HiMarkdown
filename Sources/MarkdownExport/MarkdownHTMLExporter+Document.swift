import Foundation
import MarkdownCore

extension MarkdownHTMLExporter {
    public static func htmlDocument(
        from source: String,
        title: String?,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        customCSS: String = "",
        includeDefaultStyles: Bool = true
    ) -> String {
        // One parse feeds the body render and both script-injection checks, so
        // the full source is parsed once per export (HTML / PNG / PDF all route
        // through here).
        htmlDocument(
            from: source,
            title: title,
            parsed: MarkdownParser(syntaxOptions: syntaxOptions).parse(source),
            syntaxOptions: syntaxOptions,
            customCSS: customCSS,
            includeDefaultStyles: includeDefaultStyles
        )
    }

    /// Builds the document from an already-parsed source, so the self-contained
    /// export path can reuse one parse across the body render and both math /
    /// mermaid pre-renderers.
    public static func htmlDocument(
        from source: String,
        title: String?,
        parsed: ParsedMarkdown,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        customCSS: String = "",
        includeDefaultStyles: Bool = true
    ) -> String {
        let body = renderBody(
            from: source, parsed: parsed, syntaxOptions: syntaxOptions, nestingDepth: 0,
            footnoteScope: MarkdownHTMLFootnoteScope(source: syntaxOptions.footnotes ? source : ""),
            tablesScroll: includeDefaultStyles
        )
        let escapedTitle = escapeHTML(title ?? "Untitled")
        let language = MarkdownDocumentLanguage.tag(for: parsed).map { " lang=\"\($0)\"" } ?? ""
        let mathScript = documentContainsMath(parsed: parsed) ? mathJaxHead : ""
        let mermaidScript = documentContainsMermaid(parsed: parsed) ? mermaidHead : ""
        // When styles are excluded ("HTML without styles"), emit the semantic
        // body inside a bare document so the receiving site/CMS applies its own
        // CSS. Math/diagrams still inline as self-contained SVG (they carry
        // their own styling), so the output renders without the theme sheet.
        let styleBlock: String
        if includeDefaultStyles {
            let trimmedCustom = customCSS.trimmingCharacters(in: .whitespacesAndNewlines)
            // Appended after the default stylesheet so the user's rules win.
            let customStyle = trimmedCustom.isEmpty ? "" : "\n<style>\n\(trimmedCustom)\n</style>"
            styleBlock = "\n<style>\n\(defaultCSS)\n</style>\(customStyle)"
        } else {
            styleBlock = ""
        }
        return """
        <!DOCTYPE html>
        <html\(language)>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapedTitle)</title>\(styleBlock)\(mathScript)\(mermaidScript)
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }
}

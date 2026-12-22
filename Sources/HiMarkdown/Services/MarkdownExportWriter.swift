import AppKit
import MarkdownExport
import MarkdownRender

enum MarkdownExportWriter {
    enum ExportError: Error, Equatable {
        case emptyRTFDocument
        case emptyDOCXDocument
    }

    /// Writes an HTML document whose math is pre-rendered to inline `<svg>` via
    /// the offline JavaScriptCore MathJax path, so the exported file renders
    /// math without loading the CDN script — the same self-containment the
    /// PNG/PDF exporters already get. Any expression that fails to pre-render
    /// falls back to the CDN `\(…\)` form left in `<head>`. Main-actor confined
    /// because `MathJaxSVGRenderer` owns a non-thread-safe JSContext.
    @MainActor
    static func writeSelfContainedHTML(
        source: String,
        title: String?,
        to url: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        documentURL: URL? = nil,
        workspaceFolderURL: URL? = nil
    ) async throws {
        // The theme CSS reads the app appearance and preference store, so it is
        // computed on the main actor; the parse and body build it feeds are pure
        // CPU and run off it.
        let customCSS = MarkdownExportThemeCSS.combinedCustomCSS(for: .page)
        // One parse drives the body, both script checks, and both pre-renderers.
        let (parsed, baseHTML) = await Task.detached(priority: .userInitiated) {
            let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
            let baseHTML = MarkdownHTMLExporter.htmlDocument(
                from: source,
                title: title,
                parsed: parsed,
                syntaxOptions: syntaxOptions,
                customCSS: customCSS
            )
            return (parsed, baseHTML)
        }.value
        // Math (JavaScriptCore) and Mermaid (offscreen WebKit) pre-render only on
        // the main actor; the head-stripping in the helper is cheap and rides along.
        let html = await selfContainedHTML(from: baseHTML, source: source, parsed: parsed, syntaxOptions: syntaxOptions)
        // Self-contained includes the document's local images: the file stops
        // rendering them the moment it leaves the document's folder otherwise.
        // Reading and base64-encoding those images, and the disk write, are pure
        // CPU/IO, so they run off the main actor.
        try await Task.detached(priority: .userInitiated) {
            let inlined = MarkdownExportImageScope.holdingDocumentScope(
                for: documentURL ?? imageBaseURL,
                workspaceFolderURL: workspaceFolderURL
            ) {
                MarkdownExportImageInliner.inlineLocalImages(
                    in: html, imageBaseURL: imageBaseURL,
                    imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL),
                    readImage: MarkdownExportImageScope.assetReader
                )
            }
            try inlined.write(to: url, atomically: true, encoding: .utf8)
            FileQuarantine.remove(from: url)
        }.value
    }

    /// Writes the semantic HTML body without the bundled theme stylesheet, for
    /// pasting into a CMS or a site that supplies its own CSS. Math and Mermaid
    /// still inline as self-contained SVG (they carry their own styling), so the
    /// output renders standalone despite carrying no theme styles.
    @MainActor
    static func writeHTMLWithoutStyles(
        source: String,
        title: String?,
        to url: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        documentURL: URL? = nil,
        workspaceFolderURL: URL? = nil
    ) async throws {
        // Parse and body build are pure CPU; run them off the main actor.
        let (parsed, baseHTML) = await Task.detached(priority: .userInitiated) {
            let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(source)
            let baseHTML = MarkdownHTMLExporter.htmlDocument(
                from: source, title: title, parsed: parsed, syntaxOptions: syntaxOptions,
                customCSS: "", includeDefaultStyles: false
            )
            return (parsed, baseHTML)
        }.value
        // Math (JavaScriptCore) and Mermaid (offscreen WebKit) pre-render only on
        // the main actor; the head-stripping in the helper is cheap and rides along.
        let html = await selfContainedHTML(from: baseHTML, source: source, parsed: parsed, syntaxOptions: syntaxOptions)
        // Self-contained includes the document's local images: the file stops
        // rendering them the moment it leaves the document's folder otherwise.
        // Reading and base64-encoding those images, and the disk write, are pure
        // CPU/IO, so they run off the main actor.
        try await Task.detached(priority: .userInitiated) {
            let inlined = MarkdownExportImageScope.holdingDocumentScope(
                for: documentURL ?? imageBaseURL,
                workspaceFolderURL: workspaceFolderURL
            ) {
                MarkdownExportImageInliner.inlineLocalImages(
                    in: html, imageBaseURL: imageBaseURL,
                    imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL),
                    readImage: MarkdownExportImageScope.assetReader
                )
            }
            try inlined.write(to: url, atomically: true, encoding: .utf8)
            FileQuarantine.remove(from: url)
        }.value
    }

    /// Inlines math (synchronously, JSCore) and Mermaid (async, offscreen
    /// WebKit) as SVG, then drops the now-dead CDN `<head>` loaders once
    /// nothing un-inlined remains — yielding HTML with no external references.
    /// An expression/diagram that fails to pre-render keeps its CDN markup, so
    /// the loader stays as an online fallback in that case.
    @MainActor
    private static func selfContainedHTML(
        from baseHTML: String,
        source: String,
        parsed: ParsedMarkdown,
        syntaxOptions: MarkdownSyntaxOptions
    ) async -> String {
        var html = MarkdownExportMathPreRenderer.substitutingMath(in: baseHTML, source: source, parsed: parsed)
        html = await MarkdownExportMermaidPreRenderer.substitutingMermaid(in: html, source: source, parsed: parsed)

        let hasUninlinedMath = html.contains(#"math-block">\["#)
            || html.contains(#"math-inline">\("#)
            || html.contains(#"math-block">\("#)
        if !hasUninlinedMath {
            html = html.replacingOccurrences(of: MarkdownHTMLExporter.mathJaxHead, with: "")
        }
        let hasUninlinedMermaid = html.contains(#"<pre spellcheck="false" class="mermaid">"#)
        if !hasUninlinedMermaid {
            html = html.replacingOccurrences(of: MarkdownHTMLExporter.mermaidHead, with: "")
        }
        return html
    }

    static func writeRTF(
        source: String,
        to url: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) throws {
        guard let data = MarkdownRTFExporter.rtfData(from: source, syntaxOptions: syntaxOptions) else {
            throw ExportError.emptyRTFDocument
        }

        try data.write(to: url, options: .atomic)
        FileQuarantine.remove(from: url)
    }

    static func writeDOCX(
        source: String,
        to url: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        documentURL: URL? = nil,
        workspaceFolderURL: URL? = nil
    ) throws {
        // Keep the current document and workspace grants live during the build.
        let data = MarkdownExportImageScope.holdingDocumentScope(
            for: documentURL ?? imageBaseURL,
            workspaceFolderURL: workspaceFolderURL
        ) {
            MarkdownDOCXExporter.docxData(from: source, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL)
        }
        guard let data else {
            throw ExportError.emptyDOCXDocument
        }

        try data.write(to: url, options: .atomic)
        FileQuarantine.remove(from: url)
    }
}

struct HiMarkdownExportErrorNotification: Equatable {
    let title: String
    let message: String

    private static let payloadKey = "documentOutputError"

    @MainActor
    func post(in window: NSWindow?) {
        guard let window else { return }
        NotificationCenter.default.post(
            name: .showHiMarkdownExportError, object: window, userInfo: [Self.payloadKey: self]
        )
    }

    static func delivered(_ notification: Notification, to window: NSWindow?) -> Self? {
        guard let window, notification.object as? NSWindow === window else { return nil }
        return notification.userInfo?[payloadKey] as? Self
    }

    /// A pre-built title/message, for failures without an output file (e.g. a
    /// print that never reached the print panel).
    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    init(format: String, url: URL, error: Error) {
        title = String(format: L("Could not export %@"), L(format))
        message = String(
            format: L("Hi Markdown could not write %@: %@"),
            url.lastPathComponent,
            error.localizedDescription
        )
    }
}

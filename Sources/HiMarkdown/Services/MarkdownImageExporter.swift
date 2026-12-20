import AppKit
import MarkdownExport
import MarkdownRender
import WebKit

/// Renders a Markdown source string into a single PNG image of the rendered
/// document — the document's export HTML laid out at a fixed width and captured
/// full-height, intended for sharing a document as an image.
///
/// The HTML from `MarkdownHTMLExporter.htmlDocument` is loaded into an off-screen
/// `WKWebView` pinned to the light appearance (an image is a fixed shareable
/// artifact, so the dark-mode `prefers-color-scheme` background would read
/// wrong). After the load finishes the body is reflowed to fill `width`, the
/// web view is resized to the content's full height, and WebKit snapshots the
/// whole page to a PNG. Must run on the main actor because `WKWebView` is
/// main-thread bound.

/// Default image width in points. Wide enough for comfortable prose and code
/// while keeping the file a reasonable size for sharing. A file-level constant
/// so it can serve as a default argument without main-actor isolation.
private let markdownImageDefaultWidth: CGFloat = 800

@MainActor
enum MarkdownImageExporter {
    static func writePNG(
        from source: String,
        title: String?,
        to url: URL,
        width: CGFloat = markdownImageDefaultWidth,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        documentURL: URL? = nil,
        workspaceFolderURL: URL? = nil
    ) async throws {
        let data = try await pngData(
            from: source, title: title, width: width, syntaxOptions: syntaxOptions, imageBaseURL: imageBaseURL,
            documentURL: documentURL, workspaceFolderURL: workspaceFolderURL
        )
        try data.write(to: url, options: .atomic)
        FileQuarantine.remove(from: url)
    }

    /// Renders the document to PNG bytes without touching the filesystem.
    static func pngData(
        from source: String,
        title: String?,
        width: CGFloat = markdownImageDefaultWidth,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        documentURL: URL? = nil,
        workspaceFolderURL: URL? = nil
    ) async throws -> Data {
        // The theme CSS reads the app appearance and preference store, so it is
        // computed on the main actor; the parse and body build it feeds are pure
        // CPU and run off it. One parse drives the body and both pre-renderers,
        // so a PNG export parses the full source once.
        let customCSS = MarkdownExportThemeCSS.combinedCustomCSS()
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
        // Pre-render math and Mermaid diagrams to inline SVG via the offline
        // renderers so the image doesn't depend on CDN scripts loading (and
        // diagrams render reliably, not subject to the async-CDN race). Both are
        // main-actor confined (JavaScriptCore / offscreen WebKit).
        let mermaidHTML = await MarkdownExportOfflineHTML.prepared(baseHTML: baseHTML, source: source, parsed: parsed)
        // Local images must inline: the nil-base-URL load below can neither
        // resolve relative paths nor read file:// subresources. Reading and
        // base64-encoding them is pure CPU/IO, so it runs off the main actor.
        let html = await Task.detached(priority: .userInitiated) {
            MarkdownExportImageScope.holdingDocumentScope(
                for: documentURL ?? imageBaseURL,
                workspaceFolderURL: workspaceFolderURL
            ) {
                MarkdownExportImageInliner.inlineLocalImages(
                    in: mermaidHTML, imageBaseURL: imageBaseURL,
                    imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL),
                    readImage: MarkdownExportImageScope.assetReader
                )
            }
        }.value
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        webView.appearance = NSAppearance(named: .aqua)
        let loader = ImageLoadDelegate()
        webView.navigationDelegate = loader

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loader.continuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }

        // Reflow the body to fill the requested width (the export CSS centres a
        // narrower column), then measure the full document height so the
        // snapshot captures every block, not just the initial viewport.
        let reflow = "document.body.style.maxWidth='none';"
            + "document.body.style.margin='0';"
            + "document.body.style.padding='24px';"
            + "document.documentElement.scrollHeight"
        let heightValue = try await webView.evaluateJavaScript(reflow)
        // A non-numeric height would silently crop the document to a guessed
        // height; fail the export instead so the error surfaces to the user.
        guard let heightNumber = heightValue as? NSNumber else {
            throw ImageExportError.snapshotFailed
        }
        let contentHeight = CGFloat(heightNumber.doubleValue)
        webView.frame = NSRect(x: 0, y: 0, width: width, height: contentHeight)

        // Let the resized layout settle before snapshotting.
        try await Task.sleep(nanoseconds: 50_000_000)

        let config = WKSnapshotConfiguration()
        config.rect = NSRect(x: 0, y: 0, width: width, height: contentHeight)
        config.snapshotWidth = NSNumber(value: Double(width))
        let image = try await webView.takeSnapshot(configuration: config)

        _ = loader
        guard let data = pngRepresentation(of: image) else {
            throw ImageExportError.snapshotFailed
        }
        return data
    }

    enum ImageExportError: Error { case snapshotFailed }

    private static func pngRepresentation(of image: NSImage) -> Data? {
        var rect = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = image.size
        return rep.representation(using: .png, properties: [:])
    }

    private final class ImageLoadDelegate: NSObject, WKNavigationDelegate {
        var continuation: CheckedContinuation<Void, Error>?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            continuation?.resume()
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            continuation?.resume(throwing: error)
            continuation = nil
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}

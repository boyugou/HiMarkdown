import MarkdownCore
import MarkdownExport
import MarkdownRender
import UIKit
@preconcurrency import WebKit

/// Rendered-format export for the iOS share flow: the shared HTML document
/// emitter (math pre-rendered to inline SVG via the JSCore MathJax path)
/// written to a temporary file, and a PDF printed from that HTML through an
/// offscreen WebKit view so inline SVG math and export CSS match macOS.
@MainActor
enum DocumentExport {
    // Empty source yields no EPUB. Surfaced through the existing export-failure
    // alert; Foundation supplies the localized generic description, so no new
    // localized string is needed for this near-unreachable edge (the editor's
    // documents always carry at least a heading template).
    enum EPUBShareError: Error {
        case emptyDocument
    }

    static func htmlFileURL(source: String, title: String, documentURL: URL?) throws -> URL {
        let url = temporaryURL(title: title, ext: "html")
        try renderedHTML(source: source, title: title, documentURL: documentURL).write(
            to: url,
            atomically: true,
            encoding: .utf8
        )
        return url
    }

    /// Packages the document as an EPUB 3 file via the shared, Foundation-only
    /// `MarkdownEPUBExporter` — the same generator the macOS Export menu uses.
    /// The document's folder is the base for bundling its local images into the
    /// package, mirroring the macOS path.
    static func epubFileURL(source: String, title: String, documentURL: URL?) async throws -> URL {
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        // Bundle diagrams the editor has already rendered (light theme, to match
        // the export CSS); the renderer's cache is keyed by source, not size. The
        // lookup is synchronous but satisfies the async provider signature.
        let mermaidImageProvider: (String) async -> Data? = { diagram in
            MermaidImageRenderer.shared.image(for: diagram, dark: false)?.pngData()
        }
        guard let data = await MarkdownEPUBExporter.epubData(
            from: source, title: title, imageBaseURL: imageBaseURL, mermaidImageProvider: mermaidImageProvider
        ) else {
            throw EPUBShareError.emptyDocument
        }
        let url = temporaryURL(title: title, ext: "epub")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func renderedHTML(
        source: String, title: String, documentURL: URL?, customCSS: String = ""
    ) -> String {
        let parsed = MarkdownParser().parse(source)
        let baseHTML = MarkdownHTMLExporter.htmlDocument(
            from: source, title: title, parsed: parsed, customCSS: customCSS
        )
        let mathHTML = MarkdownExportMathPreRenderer.substitutingMath(in: baseHTML, source: source, parsed: parsed)
        let mermaidHTML = substitutingMermaidImages(in: mathHTML, source: source, parsed: parsed)
        // Inline the document's local images as data: URLs so the exported file
        // still renders them once it leaves the document's folder, mirroring the
        // macOS HTML/PDF export path. imageBaseURL is the document's folder, the
        // same base the editor preview resolves sibling images against.
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        return MarkdownExportImageInliner.inlineLocalImages(
            in: mermaidHTML,
            imageBaseURL: imageBaseURL,
            imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL)
        )
    }

    /// Replaces mermaid blocks with the editor's already-rendered diagram
    /// images (light theme, as inline data: PNGs), mirroring the macOS
    /// pre-renderer's needle math. Diagrams never shown in the editor have
    /// no cached image and keep their CDN fallback markup.
    private static func substitutingMermaidImages(in html: String, source: String, parsed: ParsedMarkdown) -> String {
        let ns = source as NSString
        var result = html
        for block in parsed.blocks {
            guard case let .fencedCodeBlock(language) = block.kind,
                  language?.lowercased() == "mermaid" else { continue }
            let raw = ns.substring(with: block.contentRange)
            let stripped = stripCommonLeadingIndent(raw)
            // The editor caches by the RAW fence content and the current
            // theme; probe every combination, preferring light (the export
            // CSS forces a light palette) but accepting a dark render over
            // the CDN fallback.
            let candidates = [(raw, false), (stripped, false), (raw, true), (stripped, true)]
            guard let image = candidates.lazy.compactMap({ MermaidImageRenderer.shared.image(for: $0.0, dark: $0.1) })
                .first,
                let png = image.pngData() else { continue }
            // The cached diagram bitmap is 2x-oversampled (the editor halves it
            // back to point size when drawing); pin the export <img> to that
            // natural point width so it renders at a sensible size instead of
            // ballooning to fill the page when laid out at max-width: 100%.
            let displayWidth = max(1, Int((image.size.width / 2).rounded()))
            let replacement = "<div class=\"mermaid-svg\"><img src=\"data:image/png;base64,\(png.base64EncodedString())\" alt=\"diagram\" style=\"width: \(displayWidth)px; max-width: 100%;\"></div>"
            for body in Set([raw, stripped]) {
                let needle = "<pre spellcheck=\"false\" class=\"mermaid\">\(escapeHTML(body))</pre>"
                result = result.replacingOccurrences(of: needle, with: replacement)
            }
        }
        return result
    }

    static func pdfFileURL(source: String, title: String, documentURL: URL?) async throws -> URL {
        // The printable rectangle below supplies the margins. WebKit leaves the
        // stylesheet's page margin out when it counts pages but applies it when
        // it draws them, so a long document would lose its last pages.
        let html = renderedHTML(
            source: source, title: title, documentURL: documentURL, customCSS: "@page { margin: 0; }"
        )
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let printable = page.insetBy(dx: 43, dy: 43)

        let host = PDFWebViewHost(contentSize: printable.size)
        let webView = try host.makeWebView()
        defer { host.cleanup() }

        try await host.load(html: html, in: webView)
        await host.awaitLayout(in: webView)

        let formatter = webView.viewPrintFormatter()
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
        // US Letter at 72 dpi with 0.6" margins; UIKit paginates the markup.
        renderer.setValue(page, forKey: "paperRect")
        renderer.setValue(printable, forKey: "printableRect")

        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        for pageIndex in 0..<max(1, renderer.numberOfPages) {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: pageIndex, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()

        let url = temporaryURL(title: title, ext: "pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func temporaryURL(title: String, ext: String) -> URL {
        let safeTitle = title.isEmpty ? "Document" : title
        // A unique subdirectory per export: a stable path was overwritten
        // under a still-open share sheet (and collided across scenes), while
        // the file name itself stays the document title for the receiver.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Exports", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(safeTitle).appendingPathExtension(ext)
    }
}

@MainActor
private final class PDFWebViewHost: NSObject, WKNavigationDelegate {
    enum ExportError: LocalizedError {
        case noWindowScene
        case loadTimedOut
        case webContentProcessTerminated

        var errorDescription: String? {
            switch self {
            case .noWindowScene:
                "No window scene is available for PDF export."
            case .loadTimedOut:
                "The export preview did not finish loading."
            case .webContentProcessTerminated:
                "The export preview stopped unexpectedly."
            }
        }
    }

    private let contentSize: CGSize
    private var webView: WKWebView?
    private var hostingWindow: UIWindow?
    private var loadContinuation: CheckedContinuation<Void, Error>?

    init(contentSize: CGSize) {
        self.contentSize = contentSize
    }

    func makeWebView() throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true

        let webView = WKWebView(frame: CGRect(origin: .zero, size: contentSize), configuration: config)
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        webView.alpha = 0.01

        try attach(webView)
        self.webView = webView
        return webView
    }

    func load(html: String, in webView: WKWebView) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                self?.finishLoad(with: .failure(ExportError.loadTimedOut))
            }
        }
    }

    func awaitLayout(in webView: WKWebView) async {
        webView.setNeedsLayout()
        webView.layoutIfNeeded()

        let script = """
        new Promise(function(resolve) {
            requestAnimationFrame(function() {
                requestAnimationFrame(function() { resolve(true); });
            });
        });
        """
        try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            webView.evaluateJavaScript(script) { _, error in
                MainActor.assumeIsolated {
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        webView.setNeedsLayout()
        webView.layoutIfNeeded()
    }

    func cleanup() {
        finishLoad(with: .failure(ExportError.webContentProcessTerminated))
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        hostingWindow?.isHidden = true
        hostingWindow = nil
    }

    private func attach(_ webView: WKWebView) throws {
        if let keyWindow {
            keyWindow.insertSubview(webView, at: 0)
            return
        }

        guard let scene = windowScene else { throw ExportError.noWindowScene }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: contentSize)
        window.windowLevel = .normal
        window.alpha = 0.01
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.view.addSubview(webView)
        hostingWindow = window
    }

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first
    }

    private var windowScene: UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
    }

    private func finishLoad(with result: Result<Void, Error>) {
        guard let continuation = loadContinuation else { return }
        loadContinuation = nil
        switch result {
        case .success:
            continuation.resume()
        case let .failure(error):
            continuation.resume(throwing: error)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            finishLoad(with: .success(()))
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            finishLoad(with: .failure(error))
        }
    }

    nonisolated func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        Task { @MainActor in
            finishLoad(with: .failure(error))
        }
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Task { @MainActor in
            finishLoad(with: .failure(ExportError.webContentProcessTerminated))
        }
    }
}

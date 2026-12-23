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

    static func htmlFileURL(source: String, title: String, documentURL: URL?) async throws -> URL {
        let url = temporaryURL(title: title, ext: "html")
        try await renderedHTML(source: source, title: title, documentURL: documentURL).write(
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
        // Light diagrams match the export CSS.
        let mermaidImageProvider: (String) async -> Data? = { diagram in
            await MermaidImageRenderer.shared.drawnImage(for: diagram, dark: false)?.pngData()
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
    ) async -> String {
        let parsed = MarkdownParser().parse(source)
        let baseHTML = MarkdownHTMLExporter.htmlDocument(
            from: source, title: title, parsed: parsed, customCSS: customCSS
        )
        let mathHTML = MarkdownExportMathPreRenderer.substitutingMath(in: baseHTML, source: source, parsed: parsed)
        let mermaidHTML = await substitutingMermaidImages(in: mathHTML, source: source, parsed: parsed)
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

    /// Replaces mermaid blocks with light images as inline data: PNGs. One that
    /// the editor has not shown yet is drawn now. A diagram that cannot be drawn
    /// keeps its source.
    private static func substitutingMermaidImages(
        in html: String, source: String, parsed: ParsedMarkdown
    ) async -> String {
        let ns = source as NSString
        var result = html
        for block in parsed.blocks {
            guard case let .fencedCodeBlock(language) = block.kind,
                  language?.lowercased() == "mermaid" else { continue }
            let diagram = block.fencedCodeText(in: ns)
            guard let image = await MermaidImageRenderer.shared.drawnImage(for: diagram, dark: false),
                  let png = image.pngData() else { continue }
            // The cached diagram bitmap is 2x-oversampled (the editor halves it
            // back to point size when drawing); pin the export <img> to that
            // natural point width so it renders at a sensible size instead of
            // ballooning to fill the page when laid out at max-width: 100%.
            let displayWidth = max(1, Int((image.size.width / 2).rounded()))
            let replacement = "<div class=\"mermaid-svg\"><img src=\"data:image/png;base64,\(png.base64EncodedString())\" alt=\"diagram\" style=\"width: \(displayWidth)px; max-width: 100%;\"></div>"
            let needle = "<pre spellcheck=\"false\" class=\"mermaid\">\(escapeHTML(diagram))</pre>"
            result = result.replacingOccurrences(of: needle, with: replacement)
        }
        return result
    }

    static func pdfFileURL(
        source: String, title: String, documentURL: URL?, setup: PDFPageSetup = .stored()
    ) async throws -> URL {
        // The printable rectangle supplies the margins. WebKit leaves the
        // stylesheet's page margin out when it counts pages but applies it when
        // it draws them, so a long document would lose its last pages.
        let html = await renderedHTML(
            source: source, title: title, documentURL: documentURL, customCSS: "@page { margin: 0; }"
        )
        let host = PDFWebViewHost(contentSize: setup.textArea.size)
        let webView = try host.makeWebView()
        defer { host.cleanup() }

        let composer = PDFComposer(
            load: {
                try await host.load(html: html, in: webView)
                await host.awaitLayout(in: webView)
                webView.mediaType = "print"
                _ = try? await webView.callAsyncJavaScript(
                    MarkdownExportPageFit.script,
                    arguments: ["pageWidth": setup.textArea.width, "pageHeight": setup.textArea.height],
                    in: nil, contentWorld: .defaultClient
                )
            },
            run: { script, arguments in
                try await webView.callAsyncJavaScript(
                    script, arguments: arguments, in: nil, contentWorld: .defaultClient
                )
            },
            printPages: { try printedPages(of: webView, setup: setup) }
        )
        let data = try await composer.data(
            source: source, parsed: MarkdownParser().parse(source), title: title, setup: setup
        )
        let url = temporaryURL(title: title, ext: "pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func printedPages(of webView: WKWebView, setup: PDFPageSetup) throws -> CGPDFDocument {
        let page = CGRect(origin: .zero, size: setup.paper.size)
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
        renderer.setValue(page, forKey: "paperRect")
        renderer.setValue(setup.textArea, forKey: "printableRect")

        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        for pageIndex in 0..<max(1, renderer.numberOfPages) {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: pageIndex, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        guard let provider = CGDataProvider(data: data), let document = CGPDFDocument(provider)
        else { throw CocoaError(.fileWriteUnknown) }
        return document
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

    /// Only for a page that never finishes. A process that stops is reported
    /// by WebKit at once, and a long document on a busy or old device needs
    /// more than a quarter of a minute.
    private static let loadLimit = Duration.seconds(90)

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
                try? await Task.sleep(for: Self.loadLimit)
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

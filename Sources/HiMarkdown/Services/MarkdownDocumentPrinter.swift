import AppKit
import MarkdownExport
import MarkdownRender
@preconcurrency import WebKit

/// Prints a document by rendering its export HTML in an off-screen `WKWebView`
/// and running WebKit's print operation — the same clean, paginated, light
/// rendering used for PDF export.
///
/// This replaces printing the live editor view directly, which printed the
/// WYSIWYG surface (concealed markup, attachment glyphs) and, under dark mode,
/// near-white text that vanished on paper. The WebView is pinned to the light
/// appearance so the printout is always dark-on-light.
@MainActor
final class MarkdownDocumentPrinter: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private weak var window: NSWindow?
    /// Set once a navigation callback begins the print/readiness path, so the
    /// stalled-load watchdog knows the load did finish and must not tear down.
    private var didBeginPrinting = false
    /// Printers keep themselves alive across the async load; cleared after the
    /// print operation finishes or the load fails.
    private static var active: Set<MarkdownDocumentPrinter> = []

    func print(
        source: String, title: String?, syntaxOptions: MarkdownSyntaxOptions, in window: NSWindow,
        imageBaseURL: URL? = nil, documentURL: URL? = nil, workspaceFolderURL: URL? = nil
    ) {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 1100))
        webView.appearance = NSAppearance(named: .aqua)
        webView.navigationDelegate = self
        self.webView = webView
        self.window = window
        Self.active.insert(self)
        // Mirror the PDF export pipeline: honor the "Match editor appearance"
        // theme override via combinedCustomCSS, and pre-render math + Mermaid to
        // inline SVG offline so a math/diagram document prints rendered output
        // instead of raw `$$…$$` / `<pre class="mermaid">` source. Mermaid
        // pre-rendering is async, so the load is kicked off from a Task.
        Task { @MainActor in
            let baseHTML = MarkdownPDFExporter.htmlForExport(
                from: source,
                title: title,
                syntaxOptions: syntaxOptions,
                customCSS: MarkdownExportThemeCSS.combinedCustomCSS(for: .paper)
            )
            let mermaidHTML = await MarkdownExportOfflineHTML.prepared(
                baseHTML: baseHTML, source: source, parsed: MarkdownParser(syntaxOptions: syntaxOptions).parse(source),
                diagramLook: MarkdownExportThemeCSS.diagramLook(for: .paper)
            )
            // Local images must inline: the nil-base-URL load below can neither
            // resolve relative paths nor read file:// subresources.
            let html = MarkdownExportImageScope.holdingDocumentScope(
                for: documentURL ?? imageBaseURL,
                workspaceFolderURL: workspaceFolderURL
            ) {
                MarkdownExportImageInliner.inlineLocalImages(
                    in: mermaidHTML, imageBaseURL: imageBaseURL,
                    imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL),
                    readImage: MarkdownExportImageScope.assetReader
                )
            }
            guard self.webView === webView else { return }
            webView.loadHTMLString(html, baseURL: nil)
        }
        // Watchdog: if WebKit never delivers a finish/fail for the load (a stalled
        // navigation), nothing would tear the printer down, leaking the WKWebView
        // and keeping `self` in the static `active` set forever. Time out and
        // clean up unless a navigation callback already began printing.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard self.webView === webView, !self.didBeginPrinting else { return }
            self.postPrintError()
            self.finish()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.didBeginPrinting = true
            let paper = NSPrintInfo.shared
            await MarkdownPDFExporter.fitContent(in: webView, textArea: CGSize(
                width: paper.paperSize.width - paper.leftMargin - paper.rightMargin,
                height: paper.paperSize.height - paper.topMargin - paper.bottomMargin
            ))
            self.runPrintOperation()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.postPrintError()
            self.finish()
        }
    }

    nonisolated func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        Task { @MainActor in
            self.postPrintError()
            self.finish()
        }
    }

    private func runPrintOperation() {
        guard let webView, let window else {
            postPrintError()
            finish()
            return
        }
        guard let info = NSPrintInfo.shared.copy() as? NSPrintInfo else {
            postPrintError()
            finish()
            return
        }
        info.horizontalPagination = .automatic
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.runModal(
            for: window,
            delegate: self,
            didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
            contextInfo: nil
        )
    }

    @objc private func printOperationDidRun(
        _ operation: NSPrintOperation,
        success: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        finish()
    }

    /// Surfaces a print failure the same way export commands surface theirs, so
    /// a stalled load or a failed print setup is not a silent dead-end. Not
    /// called for a user-cancelled print panel (that is not an error).
    private func postPrintError() {
        HiMarkdownExportErrorNotification(
            title: L("Could not print"),
            message: L("Hi Markdown could not print the document.")
        ).post(in: window)
    }

    private func finish() {
        webView?.navigationDelegate = nil
        webView = nil
        Self.active.remove(self)
    }
}

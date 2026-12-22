import AppKit
import MarkdownExport
import MarkdownRender
import os
@preconcurrency import WebKit

/// Renders a Markdown source string into a PDF file at the given URL.
///
/// The HTML produced by `MarkdownHTMLExporter.htmlDocument(from:title:syntaxOptions:)` is loaded
/// into an off-screen `WKWebView`; once the navigation finishes, WebKit's print
/// operation writes a paginated PDF to `url`. The intermediate HTML is exposed
/// via `htmlForExport(from:title:)` so tests can verify the pre-PDF stage
/// without driving WebKit.
@MainActor
enum MarkdownPDFExporter {
    private static let pdfPaperSize = NSSize(width: 595.28, height: 841.89)
    private static let pdfMargin: CGFloat = 48

    /// Returns the standalone HTML document used as the source for PDF rendering.
    /// Identical to `MarkdownHTMLExporter.htmlDocument(from:title:syntaxOptions:)`;
    /// exists as a named seam so tests can assert the pre-PDF HTML without
    /// spinning up WebKit.
    static func htmlForExport(
        from source: String,
        title: String?,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        customCSS: String = ""
    ) -> String {
        MarkdownHTMLExporter.htmlDocument(
            from: source,
            title: title,
            syntaxOptions: syntaxOptions,
            customCSS: customCSS
        )
    }

    /// Renders `source` to a PDF file at `url`. Builds the HTML, loads it into an
    /// off-screen `WKWebView`, waits for the load to finish, then asks WebKit for
    /// a paginated PDF representation. Must run on the main actor because
    /// `WKWebView` is main-thread bound.
    static func writePDF(
        from source: String,
        title: String?,
        to url: URL,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageBaseURL: URL? = nil,
        documentURL: URL? = nil,
        workspaceFolderURL: URL? = nil
    ) async throws {
        _ = NSApplication.shared
        // The theme CSS reads the app appearance and preference store, so it is
        // computed on the main actor; the parse and body build it feeds are pure
        // CPU and run off it. One parse drives the body and both pre-renderers,
        // so a PDF export parses the full source once.
        let customCSS = MarkdownExportThemeCSS.combinedCustomCSS(forPaper: true)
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
        // Pre-render math and Mermaid diagrams to inline SVG offline so the PDF
        // doesn't depend on CDN scripts loading (and diagrams render reliably,
        // not subject to the async-CDN race). Both are main-actor confined
        // (JavaScriptCore / offscreen WebKit).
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
        let printInfo = makePDFPrintInfo(savingTo: url)
        let imageableSize = NSSize(
            width: printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin,
            height: printInfo.paperSize.height - printInfo.topMargin - printInfo.bottomMargin
        )
        let webView = WKWebView(frame: NSRect(origin: .zero, size: imageableSize))
        // Render light regardless of the system appearance: a PDF is a fixed,
        // printable/shareable artifact, so a dark background (which the export
        // CSS's prefers-color-scheme would pick up under dark mode) would waste
        // ink and read wrong on paper.
        webView.appearance = NSAppearance(named: .aqua)
        webView.autoresizingMask = [.width, .height]
        let window = makeOffscreenPrintWindow(for: webView, size: imageableSize)
        defer {
            webView.navigationDelegate = nil
            window.contentView = nil
            window.close()
        }

        let loader = PDFLoadDelegate()
        webView.navigationDelegate = loader

        func loadOriginalHTML() async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                loader.continuation = continuation
                webView.loadHTMLString(html, baseURL: nil)
            }
            await waitForLayout(in: webView)
            await fitWideContent(in: webView, pageWidth: imageableSize.width)
        }

        try await loadOriginalHTML()

        if parsed.blocks.contains(where: { $0.kind == .tableHeaderRow }) {
            do {
                try await MarkdownPDFTablePagination.prepare(in: webView) { probe in
                    try await printPDF(
                        from: webView,
                        to: probe,
                        in: window,
                        printInfo: makePDFPrintInfo(savingTo: probe)
                    )
                }
            } catch {
                // A failed measurement should never leak probe links into the
                // user's PDF or prevent exporting the original document.
                try await loadOriginalHTML()
            }
        }

        try await printPDF(from: webView, to: url, in: window, printInfo: printInfo)
        FileQuarantine.remove(from: url)

        // Keep `loader` alive until after PDF generation completes.
        _ = loader
    }

    private static func makePDFPrintInfo(savingTo url: URL) -> NSPrintInfo {
        let printInfo = NSPrintInfo()
        printInfo.paperSize = pdfPaperSize
        printInfo.leftMargin = pdfMargin
        printInfo.rightMargin = pdfMargin
        printInfo.topMargin = pdfMargin
        printInfo.bottomMargin = pdfMargin
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        return printInfo
    }

    private static func makeOffscreenPrintWindow(for webView: WKWebView, size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.orderBack(nil)
        return window
    }

    private static func waitForLayout(in webView: WKWebView) async {
        webView.layoutSubtreeIfNeeded()
        _ = try? await webView.evaluateJavaScript("""
        new Promise(resolve => {
          let done = () => resolve(true);
          requestAnimationFrame(() => requestAnimationFrame(done));
          setTimeout(done, 100);
        })
        """)
        webView.layoutSubtreeIfNeeded()
    }

    static func fitWideContent(in webView: WKWebView, pageWidth: CGFloat) async {
        let media = webView.mediaType
        webView.mediaType = "print"
        defer { webView.mediaType = media }
        _ = try? await webView.callAsyncJavaScript(
            MarkdownExportPageFit.script, arguments: ["pageWidth": pageWidth],
            in: nil, contentWorld: .defaultClient
        )
    }

    private static func printPDF(
        from webView: WKWebView,
        to url: URL,
        in window: NSWindow,
        printInfo: NSPrintInfo
    ) async throws {
        try? FileManager.default.removeItem(at: url)
        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false

        // `operation.run()` (the blocking, nested-run-loop variant) never returns
        // for a `WKWebView` here — it spins the web content's print path inside a
        // nested loop that never reaches end-of-document, emitting pages forever
        // (even a one-line document balloons without bound). `runModal(for:...)`
        // schedules the print on the existing run loop and signals completion via
        // the delegate, which paginates correctly and terminates.
        let didRun = await PDFPrintModalDelegate.run(operation, for: window)
        guard didRun, isPDFWritten(at: url) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
    }

    private static func isPDFWritten(at url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let fileSize = values.fileSize,
              fileSize > 4,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else {
            return false
        }
        return data.starts(with: [0x25, 0x50, 0x44, 0x46])
    }

    /// Bridges `WKNavigationDelegate` callbacks to the async load step. The
    /// continuation is resumed exactly once on the first finish/failure event.
    private final class PDFLoadDelegate: NSObject, WKNavigationDelegate {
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

    /// `@unchecked Sendable`: the only instance state is two immutable, Sendable
    /// `let`s (the continuation and an unfair-lock once-guard); the strong-ref
    /// `active` list is main-actor-isolated.
    private final class PDFPrintModalDelegate: NSObject, @unchecked Sendable {
        @MainActor private static var active: [PDFPrintModalDelegate] = []
        private let continuation: CheckedContinuation<Bool, Never>
        private let resumed = OSAllocatedUnfairLock(initialState: false)

        private init(continuation: CheckedContinuation<Bool, Never>) {
            self.continuation = continuation
        }

        @MainActor
        static func run(_ operation: NSPrintOperation, for window: NSWindow) async -> Bool {
            await withCheckedContinuation { continuation in
                let delegate = PDFPrintModalDelegate(continuation: continuation)
                active.append(delegate)
                delegate.startTimeout()
                operation.runModal(
                    for: window,
                    delegate: delegate,
                    didRun: #selector(PDFPrintModalDelegate.printOperationDidRun(_:success:contextInfo:)),
                    contextInfo: nil
                )
            }
        }

        private func startTimeout() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                self?.resume(success: false)
            }
        }

        // AppKit invokes this on the main THREAD during `runModal`, but inside
        // that nested run loop the main dispatch QUEUE is not the executing
        // context, so a @MainActor (isolated) entry point trips the runtime's
        // dispatch_assert_queue(main) executor precondition and traps
        // (EXC_BREAKPOINT). Stay `nonisolated`: the continuation resumes from any
        // context, the once-guard is lock-backed, and the main-actor `active`
        // cleanup hops onto the main actor.
        @objc nonisolated private func printOperationDidRun(
            _ operation: NSPrintOperation,
            success: Bool,
            contextInfo: UnsafeMutableRawPointer?
        ) {
            resume(success: success)
        }

        nonisolated private func resume(success: Bool) {
            let firstResume = resumed.withLock { done -> Bool in
                if done { return false }
                done = true
                return true
            }
            guard firstResume else { return }
            continuation.resume(returning: success)
            Task { @MainActor [weak self] in
                guard let self else { return }
                Self.active.removeAll { $0 === self }
            }
        }
    }
}

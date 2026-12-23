import AppKit
import OSLog
@preconcurrency import WebKit

private let mermaidDriverLog = Logger(subsystem: "com.himarkdown.editor", category: "mermaid")

/// A one-shot continuation resume shared between a WebKit completion handler and
/// a timeout, so whichever fires first resumes exactly once. Main-actor isolated:
/// WebKit delivers completion handlers for a main-thread web view on the main
/// thread and the timeout runs on the main actor, so the resumed value never
/// leaves the main actor (no cross-isolation send of a non-Sendable NSImage/SVG).
@MainActor
private final class TimeoutContinuation<T> {
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: sending T) {
        guard let pending = continuation else { return }
        continuation = nil
        pending.resume(returning: value)
    }
}

/// Owns one WKWebView and drives a single Mermaid render. Each render uses a
/// fresh driver; sharing a WebView across renders would race because
/// `mermaid.render` mutates the DOM.
@MainActor
final class MermaidWebViewDriver: NSObject, WKNavigationDelegate {
    private let html: String
    private var webView: WKWebView?
    private var window: NSWindow?
    private var didFinish: CheckedContinuation<Void, Never>?
    /// The system stopped the web view's process, so nothing will come back.
    private var isStopped = false
    // The first diagram of a session also starts WebKit and compiles the bundle,
    // which takes seconds on a busy Mac.
    private let timeoutSeconds: TimeInterval = 10

    init(html: String) {
        self.html = html
    }

    func run() async -> DiagramDrawing<NSImage> {
        let webView = makeWebView()
        let window = makeWindow(webView: webView)
        self.webView = webView
        self.window = window
        defer { cleanup() }

        await loadHarness(in: webView)
        let ready = await waitForMermaidReady()
        guard let result = ready, result.ok, result.width > 0, result.height > 0 else {
            let diagnostic = await readMermaidDiagnostic()
            mermaidDriverLog.error("Mermaid render failed: \(diagnostic, privacy: .public)")
            return ready == nil ? .unanswered : .refused
        }

        let size = NSSize(width: result.width, height: result.height)
        webView.setFrameSize(size)
        window.setContentSize(size)
        // Let the resized layout repaint before snapshotting. The readiness gate
        // already waits for web fonts and two animation frames, but the frame
        // resize here triggers one more layout/paint pass; capturing too soon can
        // grab a frame where the relaid-out label text hasn't been rastered yet.
        try? await Task.sleep(nanoseconds: 120_000_000)

        return await snapshot(webView: webView, size: size).map { .drawn($0) } ?? .unanswered
    }

    /// Loads the harness and returns the rendered diagram's `<svg>` markup
    /// (self-contained because Mermaid inlines its styles).
    func runSVG() async -> DiagramDrawing<String> {
        let webView = makeWebView()
        let window = makeWindow(webView: webView)
        self.webView = webView
        self.window = window
        defer { cleanup() }

        await loadHarness(in: webView)
        guard let result = await waitForMermaidReady() else { return .unanswered }
        guard result.ok else { return .refused }
        let svg: String? = await boundedByTimeout(fallback: nil) { done in
            webView
                .evaluateJavaScript("document.querySelector('svg') ? document.querySelector('svg').outerHTML : null") { value, _ in
                    MainActor.assumeIsolated { done(value as? String) }
                }
        }
        return svg.map { .drawn($0) } ?? .unanswered
    }

    private struct Ready {
        let ok: Bool
        let width: Double
        let height: Double
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        webView.navigationDelegate = self
        return webView
    }

    private func makeWindow(webView: WKWebView) -> NSWindow {
        // takeSnapshot requires the view be in a window with layer-backing.
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = webView
        return window
    }

    private func loadHarness(in webView: WKWebView) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            didFinish = cont
            webView.loadHTMLString(html, baseURL: nil)
            // Bound the navigation wait. The continuation is otherwise resumed
            // only by didFinish/didFail; if WebKit never delivers either (a
            // stalled load), the render task would suspend forever and the
            // offscreen window would leak. After the timeout, resume the still-
            // pending continuation so the render falls through to the readiness
            // check and cleanup. Whoever resumes first nils `didFinish`, and both
            // paths run on the main actor, so there is no double-resume.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((self?.timeoutSeconds ?? 0) * 1_000_000_000))
                guard let self, let pending = self.didFinish else { return }
                self.didFinish = nil
                pending.resume()
            }
        }
    }

    private func snapshot(webView: WKWebView, size: NSSize) async -> NSImage? {
        let snapshotConfig = WKSnapshotConfiguration()
        snapshotConfig.rect = CGRect(origin: .zero, size: size)
        snapshotConfig.afterScreenUpdates = true
        // Oversample 2x: capture the diagram at twice its natural width so the
        // editor can display it larger (filling more of the content width) and
        // still crisply on Retina, downscaling the extra pixels. `snapshotWidth`
        // is in points; the resulting image's point size is ~2x the diagram.
        snapshotConfig.snapshotWidth = NSNumber(value: Double(size.width) * 2)
        return await boundedByTimeout(fallback: nil) { done in
            webView.takeSnapshot(with: snapshotConfig) { image, _ in
                MainActor.assumeIsolated { done(image) }
            }
        }
    }

    private func waitForMermaidReady() async -> Ready? {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline, !isStopped {
            if let value = await readMermaidReady() {
                return value
            }
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
        return nil
    }

    /// Reads a human-readable diagnostic for a failed render: the harness's
    /// captured error, whether the Mermaid bundle exposed `window.mermaid`, and
    /// the readiness object — surfaced via os_log so a render that silently falls
    /// back to source can be traced from Console / `log show`.
    private func readMermaidDiagnostic() async -> String {
        guard let webView else { return "no webview" }
        let probe = """
        JSON.stringify({
          ready: window.__mermaidReady || null,
          mermaidType: typeof window.mermaid,
          hasRender: !!(window.mermaid && window.mermaid.render)
        })
        """
        return await boundedByTimeout(fallback: "probe timed out — web process unresponsive") { done in
            webView.evaluateJavaScript(probe) { value, error in
                MainActor.assumeIsolated {
                    if let value = value as? String { done(value) }
                    else { done("probe failed: \(error.map { String(describing: $0) } ?? "timeout — JS never ran")") }
                }
            }
        }
    }

    private func readMermaidReady() async -> Ready? {
        guard let webView else { return nil }
        return await boundedByTimeout(fallback: nil) { done in
            webView
                .evaluateJavaScript("window.__mermaidReady ? JSON.stringify(window.__mermaidReady) : null") { result, _ in
                    MainActor.assumeIsolated {
                        guard let json = result as? String,
                              let data = json.data(using: .utf8),
                              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            done(nil)
                            return
                        }
                        let ok = dict["ok"] as? Bool ?? false
                        let width = (dict["width"] as? Double) ?? Double(dict["width"] as? Int ?? 0)
                        let height = (dict["height"] as? Double) ?? Double(dict["height"] as? Int ?? 0)
                        done(Ready(ok: ok, width: width, height: height))
                    }
                }
        }
    }

    /// Awaits a WebKit completion handler but resumes with `fallback` if it does
    /// not fire within `timeoutSeconds`. WebKit drops the completion handler when
    /// the web-content process terminates (memory pressure, a crash in the
    /// Mermaid bundle); without this bound the render would suspend forever, and
    /// since the shared render queue only clears `isRendering` after the await
    /// returns, one wedged render would blank every later diagram in the session.
    private func boundedByTimeout<T>(
        fallback: sending T,
        _ start: (@escaping @MainActor (sending T) -> Void) -> Void
    ) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            let box = TimeoutContinuation(continuation)
            start { value in box.resume(value) }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(self.timeoutSeconds * 1_000_000_000))
                box.resume(fallback)
            }
        }
    }

    private func cleanup() {
        window?.orderOut(nil)
        window?.contentView = nil
        webView?.navigationDelegate = nil
        webView = nil
        window = nil
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The web-content process died mid-render: WebKit will never deliver the
        // pending load/eval/snapshot callback, so resume the load continuation
        // now (the bounded eval/snapshot awaits fall through on their timeout).
        Task { @MainActor in
            self.isStopped = true
            let cont = self.didFinish
            self.didFinish = nil
            cont?.resume()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            let cont = self.didFinish
            self.didFinish = nil
            cont?.resume()
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            let cont = self.didFinish
            self.didFinish = nil
            cont?.resume()
        }
    }
}

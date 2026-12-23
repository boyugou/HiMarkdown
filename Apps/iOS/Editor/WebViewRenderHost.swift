import UIKit
@preconcurrency import WebKit

/// A one-shot continuation resume shared between a WebKit completion handler and
/// a timeout, so whichever fires first resumes exactly once. Main-actor isolated:
/// WebKit delivers completion handlers for a main-thread web view on the main
/// thread and the timeout runs on the main actor, so the resumed value never
/// leaves the main actor.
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

/// Shared scaffolding for the iOS offscreen-`WKWebView` render drivers (the
/// Mermaid snapshot driver and the MathJax SVG-to-PNG driver). Owns the web view
/// lifecycle they have in common: attaching it behind the key window so WebKit
/// actually lays out and rasterizes it (a fully off-screen web view does not
/// render on iOS) while the opaque editor above keeps it invisible, bridging the
/// `didFinish`/`didFail` navigation callbacks into a single continuation, loading
/// HTML with a timeout backstop, polling JavaScript on an interval until a result
/// appears, and teardown.
///
/// A subclass supplies only what differs: the configured web view, the harness
/// HTML, and how a finished render is read back (a `takeSnapshot`, a canvas PNG).
@MainActor
class WebViewRenderHost: NSObject, WKNavigationDelegate {
    private(set) var webView: WKWebView?
    private var didFinish: CheckedContinuation<Void, Never>?
    /// The system stopped the web view's process, so nothing will come back.
    private var isStopped = false

    /// Stores `webView` and inserts it behind everything in the key window so
    /// WebKit lays it out and rasterizes it off-screen.
    func attach(_ webView: WKWebView) {
        self.webView = webView
        keyWindow?.insertSubview(webView, at: 0)
    }

    var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first
    }

    /// Loads `html` and resolves when the navigation finishes or `timeout`
    /// elapses (whichever is first), so a stalled load cannot hang the render.
    func load(html: String, in webView: WKWebView, timeout: TimeInterval) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            didFinish = cont
            webView.loadHTMLString(html, baseURL: nil)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, let pending = self.didFinish else { return }
                self.didFinish = nil
                pending.resume()
            }
        }
    }

    /// Polls `read` every `interval` nanoseconds until it returns a non-nil value
    /// or `timeout` elapses, or the web view's process has stopped. `read` evaluates JavaScript against the live web view.
    func pollJS<T>(timeout: TimeInterval, interval: UInt64, read: () async -> T?) async -> T? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !isStopped {
            if let value = await read() { return value }
            try? await Task.sleep(nanoseconds: interval)
        }
        return nil
    }

    /// Awaits a WebKit completion handler (evaluateJavaScript / takeSnapshot) but
    /// resumes with `fallback` after `timeout` if it never fires. WebKit drops the
    /// completion handler when the web-content process terminates (memory pressure
    /// — more common on iOS), so without this bound the render suspends forever,
    /// and since the shared render queue clears `isRendering` only after the await
    /// returns, one wedge blanks every later diagram/equation in the session.
    func boundedByTimeout<T>(
        timeout: TimeInterval,
        fallback: sending T,
        _ start: (@escaping @MainActor (sending T) -> Void) -> Void
    ) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            let box = TimeoutContinuation(continuation)
            start { value in box.resume(value) }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                box.resume(fallback)
            }
        }
    }

    func cleanup() {
        webView?.removeFromSuperview()
        webView?.navigationDelegate = nil
        webView = nil
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The web-content process died mid-render: WebKit will never deliver the
        // pending load callback, so resume the load wait now (bounded eval/
        // snapshot awaits fall through on their own timeout).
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

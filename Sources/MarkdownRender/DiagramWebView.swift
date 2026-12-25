import Foundation
import PlatformKit
@preconcurrency import WebKit

/// A diagram as the editors draw it and as web pages hold it.
public struct Diagram {
    public let picture: DiagramPicture
    /// The drawing without anything around it. It becomes smaller in a column narrower than itself.
    public let svg: String
}

/// Draws one diagram with Mermaid in a web view that nobody sees. Mermaid needs the document of a
/// browser and changes it, so each drawing has a web view of its own.
@MainActor
final class DiagramWebView: NSObject, WKNavigationDelegate {
    /// The first diagram of a session also starts WebKit and compiles the script, which takes seconds
    /// on a busy or slow device.
    private static let patience: Duration = .seconds(10)

    private let webView: WKWebView
    /// The system stopped the web view's process, so nothing will come back.
    private var isStopped = false
    private var loading: Answer<Void>?
    #if canImport(AppKit)
    private let window: NSWindow
    #endif

    private let began = ContinuousClock.now
    private static var count = 0
    private var number = 0
    private func note(_ text: String) {
        print("DIAGRAM \(number) \(ContinuousClock.now - began) \(text)")
    }

    static func draw(_ source: String, look: DiagramLook, script: String) async -> DiagramDrawing<Diagram> {
        let view = DiagramWebView()
        count += 1
        view.number = count
        view.describeWindow()
        defer { view.close() }
        return await view.draw(DiagramPage.html(source: source, look: look, script: script))
    }

    private override init() {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 1000)
        webView = WKWebView(frame: frame, configuration: WKWebViewConfiguration())
        #if canImport(AppKit)
        // WebKit draws only what is in a window. This one is never ordered in.
        window = NSWindow(
            contentRect: frame.offsetBy(dx: -10_000, dy: -10_000), styleMask: [.borderless], backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        super.init()
        window.contentView = webView
        #else
        super.init()
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        // Behind everything in a window: WebKit draws nothing that is outside of the screen.
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        (windows.first(where: \.isKeyWindow) ?? windows.first)?.insertSubview(webView, at: 0)
        #endif
        webView.navigationDelegate = self
    }

    private func describeWindow() {
        #if !canImport(AppKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                note("window \(type(of: window)) \(window.frame.size) hidden \(window.isHidden) key \(window.isKeyWindow) alpha \(window.alpha) used \(window === webView.window)")
            }
        }
        note("app \(UIApplication.shared.applicationState.rawValue) scenes \(scenes.map(\.activationState.rawValue)) in window \(webView.window != nil)")
        #endif
    }

    private func close() {
        note("close")
        webView.navigationDelegate = nil
        #if canImport(AppKit)
        window.contentView = nil
        window.close()
        #else
        webView.removeFromSuperview()
        #endif
    }

    private struct Report: Decodable {
        var width: Double?
        var height: Double?
        var svg: String?
        var error: String?
    }

    private func draw(_ html: String) async -> DiagramDrawing<Diagram> {
        await answer(orElse: ()) { loading in
            self.loading = loading
            webView.loadHTMLString(html, baseURL: nil)
        }
        note("loaded, loading \(webView.isLoading) stopped \(isStopped)")
        guard let report = await report() else {
            note("no report")
            describeWindow()
            return .unanswered
        }
        note("report \(report.error ?? "fine")")
        guard let width = report.width, let height = report.height, let svg = report.svg, width > 0, height > 0 else {
            return .refused
        }
        let size = CGSize(width: width.rounded(.up), height: height.rounded(.up))
        webView.frame.size = size
        #if canImport(AppKit)
        window.setContentSize(size)
        #endif
        let options = WKPDFConfiguration()
        options.rect = CGRect(origin: .zero, size: size)
        options.allowTransparentBackground = true
        let pdf: Data? = await answer(orElse: nil) { answer in
            webView.createPDF(configuration: options) { answer.give(try? $0.get()) }
        }
        note("pdf \(pdf?.count ?? -1)")
        return pdf.flatMap(DiagramPicture.init(pdf:)).map { .drawn(Diagram(picture: $0, svg: svg)) } ?? .unanswered
    }

    /// What the page says once the drawing is complete.
    private func report() async -> Report? {
        let deadline = ContinuousClock.now + Self.patience
        while ContinuousClock.now < deadline, !isStopped {
            let text: String? = await answer(orElse: nil) { answer in
                webView.evaluateJavaScript("window.diagram || null") { value, _ in answer.give(value as? String) }
            }
            if text == nil {
                let state: String? = await answer(orElse: "unanswered") { answer in
                    webView.evaluateJavaScript("document.readyState + ' ' + document.visibilityState + ' ' + (typeof window.mermaid)") { value, error in
                        answer.give("\(value ?? "nil") \(error.map { "\($0)" } ?? "")")
                    }
                }
                note("state \(state ?? "")")
            }
            if let text { return try? JSONDecoder().decode(Report.self, from: Data(text.utf8)) }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return nil
    }

    // MARK: Answers that may never come

    /// The first of an answer and the end of the patience counts, the other one is ignored.
    @MainActor
    private final class Answer<Value> {
        private var continuation: CheckedContinuation<Value, Never>?

        init(_ continuation: CheckedContinuation<Value, Never>) { self.continuation = continuation }

        func give(_ value: sending Value) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }

    /// WebKit forgets its completion handlers when its process ends. A drawing that waited for one
    /// would keep all later diagrams waiting.
    private func answer<Value>(orElse fallback: sending Value, _ ask: (Answer<Value>) -> Void) async -> Value {
        await withCheckedContinuation { continuation in
            let answer = Answer<Value>(continuation)
            ask(answer)
            Task {
                try? await Task.sleep(for: Self.patience)
                answer.give(fallback)
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) { loading?.give(()) }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) { loading?.give(()) }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isStopped = true
        note("process ended")
        loading?.give(())
    }
}

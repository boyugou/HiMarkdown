import MarkdownRender
import UIKit
@preconcurrency import WebKit

/// Drives a single Mermaid render in an offscreen `WKWebView` on iOS, mirroring
/// the macOS driver. `takeSnapshot` requires the view to be in a window and laid
/// out, so `WebViewRenderHost` keeps the web view as a hidden, off-screen subview
/// of the key window for the duration of the render.
@MainActor
final class MermaidWebViewDriver: WebViewRenderHost {
    private let html: String
    // Generous because the first Mermaid render in a session also loads and
    // compiles the bundle in the web view; a cold start on a slow device can
    // exceed a few seconds.
    private let timeoutSeconds: TimeInterval = 10

    init(html: String) {
        self.html = html
    }

    func run() async -> DiagramDrawing<UIImage> {
        let webView = makeWebView()
        attach(webView)
        defer { cleanup() }

        await load(html: html, in: webView, timeout: timeoutSeconds)
        guard let result = await pollJS(timeout: timeoutSeconds, interval: 30_000_000, read: readMermaidReady)
        else { return .unanswered }
        guard result.ok, result.width > 0, result.height > 0 else { return .refused }

        // Never make the frame narrower: under the iOS viewport meta the SVG
        // reports less than its rendered width, and a frame of that width reflows
        // the diagram and clips its last node. A diagram taller than the frame
        // needs a taller one, because the snapshot only holds what is inside it.
        webView.frame.size.height = max(webView.frame.height, (result.height + 40).rounded(.up))
        try? await Task.sleep(nanoseconds: 120_000_000)
        return await drawnDiagram(in: webView).map { .drawn($0) } ?? .unanswered
    }

    /// The diagram without the empty page around it. The reported geometry is not
    /// exact enough to cut along, so a small snapshot of the page finds what was
    /// drawn and a second one takes only that part, sharp enough for the screen.
    private func drawnDiagram(in webView: WKWebView) async -> UIImage? {
        let page = webView.bounds
        guard let overview = await snapshot(page, of: webView, pixelsPerPoint: 1),
              let drawn = Self.drawnBounds(in: overview, pageWidth: page.width) else { return nil }
        let bounds = drawn.insetBy(dx: -6, dy: -6).intersection(page).integral
        // The shared sizing math (MarkdownAttributeRenderer+CodeBlockStyles) and
        // the export expect two points for each point of the diagram, and each of
        // those shows as many pixels as the screen has for a point.
        let sharp = 2 * webView.traitCollection.displayScale
        guard let pixels = await snapshot(bounds, of: webView, pixelsPerPoint: sharp) else { return nil }
        return UIImage(cgImage: pixels, scale: CGFloat(pixels.width) / (bounds.width * 2), orientation: .up)
    }

    /// The part of the page, in its own points, that has something drawn on it.
    /// The page is transparent. Nil when nothing was drawn: an image of an empty
    /// page would push the text below the diagram off the screen.
    private static func drawnBounds(in page: CGImage, pageWidth: CGFloat) -> CGRect? {
        let hasAlpha: [CGImageAlphaInfo] = [.premultipliedFirst, .first, .premultipliedLast, .last]
        guard hasAlpha.contains(page.alphaInfo), let data = page.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { return nil }
        let bytesPerPixel = page.bitsPerPixel / 8
        let alphaFirst = page.alphaInfo == .premultipliedFirst || page.alphaInfo == .first
        // Alpha is the last byte of a big-endian RGBA or a little-endian ARGB pixel.
        let little = page.byteOrderInfo == .order32Little
        let alpha = alphaFirst == little ? bytesPerPixel - 1 : 0
        var minX = page.width, minY = page.height, maxX = -1, maxY = -1
        for y in 0..<page.height {
            let row = bytes + y * page.bytesPerRow + alpha
            for x in 0..<page.width where row[x * bytesPerPixel] > 10 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return nil }
        let scale = pageWidth / CGFloat(page.width)
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
            .applying(CGAffineTransform(scaleX: scale, y: scale))
    }

    private struct Ready {
        let ok: Bool
        let width: Double
        let height: Double
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 1400), configuration: config)
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        return webView
    }

    /// WebKit answers with an empty image when a side is longer than 8192 pixels,
    /// so a very tall diagram gets fewer pixels for a point.
    private func snapshot(_ rect: CGRect, of webView: WKWebView, pixelsPerPoint: CGFloat) async -> CGImage? {
        let scale = min(pixelsPerPoint, 8000 / max(rect.width, rect.height))
        let config = WKSnapshotConfiguration()
        config.rect = rect
        config.snapshotWidth = NSNumber(value: Double(rect.width * scale / webView.traitCollection.displayScale))
        config.afterScreenUpdates = true
        let captured: UIImage? = await boundedByTimeout(timeout: timeoutSeconds, fallback: nil) { done in
            webView.takeSnapshot(with: config) { image, _ in
                MainActor.assumeIsolated { done(image) }
            }
        }
        return captured?.cgImage
    }

    private func readMermaidReady() async -> Ready? {
        guard let webView else { return nil }
        return await boundedByTimeout(timeout: timeoutSeconds, fallback: nil) { done in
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
}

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
    // exceed a few seconds, and a timeout here is remembered as a failure.
    private let timeoutSeconds: TimeInterval = 10

    init(html: String) {
        self.html = html
    }

    func run() async -> UIImage? {
        let webView = makeWebView()
        attach(webView)

        await load(html: html, in: webView, timeout: timeoutSeconds)
        guard let result = await pollJS(timeout: timeoutSeconds, interval: 30_000_000, read: readMermaidReady),
              result.ok, result.width > 0, result.height > 0 else {
            cleanup()
            return nil
        }

        // Do NOT resize the web view to the harness-reported diagram size. Under
        // the iOS viewport meta the SVG's self-reported geometry
        // (getBoundingClientRect) under-reports its rendered extent, and resizing
        // the frame to that narrow size reflows the diagram and clips its last
        // node. The diagram already renders at its natural size in the generous
        // render frame; snapshot that frame as-is and let croppedToContent trim
        // the transparent margin back to the true diagram bounds.
        try? await Task.sleep(nanoseconds: 120_000_000)
        let image = await snapshot(webView: webView, size: webView.frame.size).map(Self.croppedToContent)
        cleanup()
        return image
    }

    /// Trims fully transparent margins around the rendered diagram. The harness
    /// sizes the snapshot to the SVG's bounding box plus padding, but Mermaid's
    /// SVG geometry can leave transparent space above/around the drawn content, so
    /// the raw snapshot has a tall transparent band that pushed the diagram down
    /// inside its reserved carrier. Cropping to the opaque content bounds makes the
    /// image hug the diagram. The editor render uses a transparent background, so
    /// there are real transparent margins to trim; an opaque image (every pixel
    /// opaque) crops to itself and is unchanged.
    private static func croppedToContent(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage,
              let data = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return image }
        let width = cg.width, height = cg.height
        let bytesPerRow = cg.bytesPerRow, bytesPerPixel = cg.bitsPerPixel / 8
        let alphaInfo = cg.alphaInfo
        // Alpha byte position from the alpha-first/last flag; RGB order is
        // irrelevant for reading alpha. Bail (no crop) on formats without alpha.
        let alphaOffset: Int
        switch alphaInfo {
        case .premultipliedLast, .last: alphaOffset = bytesPerPixel - 1
        case .premultipliedFirst, .first: alphaOffset = 0
        default: return image
        }
        guard width > 0, height > 0, bytesPerPixel >= 1 else { return image }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * bytesPerRow
            for x in 0..<width where ptr[row + x * bytesPerPixel + alphaOffset] > 10 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return image }
        let pad = Int((6 * image.scale).rounded())
        let x0 = max(0, minX - pad), y0 = max(0, minY - pad)
        let cropRect = CGRect(
            x: x0, y: y0,
            width: min(width - x0, maxX - minX + 1 + 2 * pad),
            height: min(height - y0, maxY - minY + 1 + 2 * pad)
        )
        guard cropRect.width > 0, cropRect.height > 0, let cropped = cg.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
    }

    private struct Ready {
        let ok: Bool
        let width: Double
        let height: Double
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        // Tall enough to contain a multi-node diagram at its natural size (the
        // snapshot captures this whole frame and croppedToContent trims the empty
        // margin), since the render is no longer resized to a measured box.
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 1400), configuration: config)
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        return webView
    }

    private func snapshot(webView: WKWebView, size: CGSize) async -> UIImage? {
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(origin: .zero, size: size)
        // Capture at 2x like the macOS driver: the shared block-image sizing math
        // (MarkdownAttributeRenderer+CodeBlockStyles) treats the rendered image as
        // oversampled 2x and halves it back to point size. Without this the diagram
        // comes back at half width and never fills its column.
        config.snapshotWidth = NSNumber(value: Double(size.width) * 2)
        config.afterScreenUpdates = true
        return await boundedByTimeout(timeout: timeoutSeconds, fallback: nil) { done in
            webView.takeSnapshot(with: config) { image, _ in
                MainActor.assumeIsolated { done(image) }
            }
        }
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

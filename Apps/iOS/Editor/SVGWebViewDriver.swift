import UIKit
@preconcurrency import WebKit

/// Rasterizes a self-contained, pixel-sized `<svg>` string to a transparent
/// `UIImage` via a `WKWebView`. Used for MathJax math, whose SVG iOS cannot
/// decode natively.
///
/// The SVG is drawn into a `<canvas>` (from a blob-URL `Image`) and read back as
/// a PNG data URL, rather than `WKWebView.takeSnapshot`: snapshotting inline SVG
/// drops glyph `<path>`s nested under `scale(1,-1)`/`translate` groups (only the
/// fraction-bar `<rect>` survives), whereas the canvas raster honors the full
/// transform tree. Loading the SVG as an `Image` also renders it in secure
/// static mode, so `currentColor` resolves to black, ready for the caller's tint.
@MainActor
final class SVGWebViewDriver: WebViewRenderHost {
    private let svg: String
    private let timeoutSeconds: TimeInterval = 3
    private let renderScale: CGFloat = 3

    init(svg: String) {
        self.svg = svg
    }

    func run() async -> UIImage? {
        let webView = makeWebView()
        attach(webView)

        await load(html: html(), in: webView, timeout: timeoutSeconds)
        let image = await pollJS(timeout: timeoutSeconds, interval: 25_000_000, read: readPNG)
        cleanup()
        return image
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 4, height: 4), configuration: config)
        webView.navigationDelegate = self
        return webView
    }

    private func html() -> String {
        let svgJSON = (try? String(data: JSONEncoder().encode(svg), encoding: .utf8)) ?? "\"\""
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"></head><body>
        <script>
          (function () {
            try {
              const svgText = \(svgJSON);
              const scale = \(Int(renderScale));
              const img = new Image();
              const blob = new Blob([svgText], { type: 'image/svg+xml;charset=utf-8' });
              const url = URL.createObjectURL(blob);
              img.onload = function () {
                const w = img.naturalWidth || img.width;
                const h = img.naturalHeight || img.height;
                if (!w || !h) { window.__png = { ok: false }; return; }
                const canvas = document.createElement('canvas');
                canvas.width = Math.ceil(w * scale);
                canvas.height = Math.ceil(h * scale);
                const ctx = canvas.getContext('2d');
                ctx.setTransform(scale, 0, 0, scale, 0, 0);
                ctx.drawImage(img, 0, 0, w, h);
                window.__png = { ok: true, data: canvas.toDataURL('image/png'), width: w, height: h };
              };
              img.onerror = function () { window.__png = { ok: false }; };
              img.src = url;
            } catch (e) { window.__png = { ok: false }; }
          })();
        </script></body></html>
        """
    }

    private func readPNG() async -> UIImage? {
        guard let webView else { return nil }
        let dataURL: String? = await boundedByTimeout(timeout: timeoutSeconds, fallback: nil) { done in
            webView.evaluateJavaScript("window.__png && window.__png.ok ? window.__png.data : null") { result, _ in
                MainActor.assumeIsolated { done(result as? String) }
            }
        }
        guard let dataURL,
              let comma = dataURL.range(of: ","),
              let data = Data(base64Encoded: String(dataURL[comma.upperBound...])),
              let image = UIImage(data: data, scale: renderScale) else {
            return nil
        }
        return image
    }
}

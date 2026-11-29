import UIKit
import MarkdownRender

/// iOS rasterizer for MathJax math SVG, installed as `MathJaxSVGImage.svgRasterizer`.
/// The renderer asks for an image synchronously while laying out math; this
/// returns the cached bitmap or nil, enqueuing an offscreen WKWebView render on a
/// miss and notifying `onImageAvailable` so the editor re-renders once it lands.
@MainActor
final class MathSVGImageRenderer {
    static let shared = MathSVGImageRenderer()

    var onImageAvailable: (() -> Void)?

    private let cache = LRUCache<String, UIImage>(capacity: 256)
    private var pendingKeys: [String] = []
    private var inflight: Set<String> = []
    private var failedKeys: Set<String> = []
    private var isRendering = false

    /// Installs `self` as the renderer's SVG rasterizer hook. Call once at launch.
    static func install() {
        MathJaxSVGImage.svgRasterizer = { svg in
            MainActor.assumeIsolated { shared.image(forSVG: svg) }
        }
    }

    /// Synchronous probe: cached untinted image, or nil while a render is queued.
    func image(forSVG svg: String) -> UIImage? {
        if let cached = cache.value(forKey: svg) { return cached }
        guard !inflight.contains(svg), !pendingKeys.contains(svg), !failedKeys.contains(svg) else {
            return nil
        }
        pendingKeys.append(svg)
        pumpRenderQueue()
        return nil
    }

    /// Clears the failed-render set so equations that failed transiently (a
    /// timed-out or web-process-killed render) are re-attempted on the next
    /// render pass. Mirrors `MermaidImageRenderer.retryFailedRenders`; without it
    /// a once-failed static equation stays blank for the rest of the session.
    func retryFailedRenders() {
        failedKeys.removeAll()
    }

    private func pumpRenderQueue() {
        guard !isRendering, !pendingKeys.isEmpty else { return }
        let svg = pendingKeys.removeFirst()
        isRendering = true
        inflight.insert(svg)
        Task { @MainActor in
            // Reset and pump from a defer so an abnormal return can never leave
            // isRendering stuck true and wedge the whole queue. The driver's
            // awaits are timeout-bounded, so run() always returns.
            defer {
                inflight.remove(svg)
                isRendering = false
                pumpRenderQueue()
            }
            if let image = await SVGWebViewDriver(svg: svg).run() {
                cache.insert(image, forKey: svg)
                onImageAvailable?()
            } else {
                failedKeys.insert(svg)
            }
        }
    }
}

import MarkdownRender
import UIKit

/// Renders ```mermaid``` blocks to `UIImage` on iOS, mirroring the macOS
/// renderer: a synchronous cache probe that enqueues an offscreen WKWebView
/// render on a miss and notifies a callback when the image lands, so the editor
/// can run one more render pass and paint it.
@MainActor
final class MermaidImageRenderer {
    static let shared = MermaidImageRenderer()

    /// Called (on the main actor) when a queued render completes successfully,
    /// so observers re-render to pick up the now-cached image.
    var onImageAvailable: (() -> Void)?

    private let cache = LRUCache<CacheKey, UIImage>(capacity: 64)
    private var pendingKeys: [CacheKey] = []
    private var inflight: Set<CacheKey> = []
    private var failedKeys: Set<CacheKey> = []
    private var isRendering = false

    private struct CacheKey: Hashable {
        let source: String
        let theme: String
    }

    private lazy var vendoredJS: String? = {
        guard let url = Bundle.main.url(forResource: "mermaid.bundle", withExtension: "js"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }()

    /// Synchronous provider for `MarkdownAttributeRenderer.mermaidImageProvider`:
    /// returns the cached diagram or nil, enqueuing an async render on a miss.
    func image(for source: String, dark: Bool) -> UIImage? {
        let key = CacheKey(source: source, theme: dark ? "dark" : "light")
        if let cached = cache.value(forKey: key) { return cached }
        guard !inflight.contains(key), !pendingKeys.contains(key), !failedKeys.contains(key) else {
            return nil
        }
        pendingKeys.append(key)
        pumpRenderQueue()
        return nil
    }

    /// For an export, which cannot come back when the image is ready.
    func drawnImage(for source: String, dark: Bool) async -> UIImage? {
        let key = CacheKey(source: source, theme: dark ? "dark" : "light")
        if let cached = cache.value(forKey: key) { return cached }
        guard !failedKeys.contains(key), let image = await renderAsync(key: key) else { return nil }
        cache.insert(image, forKey: key)
        return image
    }

    /// Forgets remembered failures so the next pass re-attempts them (manual
    /// refresh escape hatch).
    func retryFailedRenders() {
        failedKeys.removeAll()
    }

    private func pumpRenderQueue() {
        guard !isRendering, !pendingKeys.isEmpty else { return }
        let key = pendingKeys.removeFirst()
        isRendering = true
        inflight.insert(key)
        Task { @MainActor in
            // Reset and pump from a defer so an abnormal return can never leave
            // isRendering stuck true and wedge the whole queue. The driver's
            // awaits are timeout-bounded, so renderAsync always returns.
            defer {
                inflight.remove(key)
                isRendering = false
                pumpRenderQueue()
            }
            if let image = await renderAsync(key: key) {
                cache.insert(image, forKey: key)
                onImageAvailable?()
            } else {
                failedKeys.insert(key)
            }
        }
    }

    private func renderAsync(key: CacheKey) async -> UIImage? {
        guard let vendoredJS else { return nil }
        let driver = MermaidWebViewDriver(
            html: MermaidDiagramHarness.html(
                source: key.source,
                theme: key.theme,
                vendoredJS: vendoredJS,
                transparentBackground: true
            )
        )
        return await driver.run()
    }
}

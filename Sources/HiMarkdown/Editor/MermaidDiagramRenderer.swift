import AppKit

/// Renders Mermaid diagrams into `NSImage` from a markdown ` ```mermaid ` block's
/// source text. Mermaid requires a DOM (unlike MathJax, which the app ships as
/// a DOM-free JavaScriptCore bundle), so we vendor `mermaid.bundle.js` as an
/// IIFE that assigns the module to `window.mermaid`, then drive it inside an
/// offscreen WebKit view loaded entirely from `loadHTMLString` with the JS
/// inlined — no CDN, no runtime network, sandbox-safe.
///
/// `render(source:)` is async, returns `nil` when Mermaid fails (invalid
/// syntax, unsupported diagram type, JS error), and caches successful results
/// keyed on the source text + appearance + body-font-size so the editor's
/// per-render styling pass can hit the cache without re-driving WebKit. The
/// cache is paired with an observer registry the editor surfaces register on,
/// so a successful async render invalidates each live window's render snapshot
/// and triggers one more render pass that paints the now-cached image into the
/// `MarkdownTextStorage`.
@MainActor
final class MermaidDiagramRenderer {
    static let shared = MermaidDiagramRenderer()

    /// Cached rendered diagrams. Keyed on `(source, theme, pointSize)` since
    /// the theme and font size shipped with the harness affect the rendered
    /// image. LRU-bounded: Mermaid blocks are few per document but the renderer
    /// is a process-wide singleton that lives for the whole session, so editing
    /// many diagram-bearing documents would otherwise grow the cache without
    /// limit.
    private let cache = LRUCache<CacheKey, NSImage>(capacity: 64)
    /// Source strings currently being rendered. Avoids kicking the same
    /// render twice when several editor passes hit the same uncached block.
    private var inflight: Set<CacheKey> = []
    /// Editor surfaces to notify when a render completes with a non-nil image,
    /// so each live window invalidates its last-rendered snapshot and runs one
    /// more render pass to paint the diagram. Every document window registers,
    /// so completion fans out to all of them rather than only the last created.
    private let imageObservers = AsyncRenderedImageObserverRegistry()

    func addImageObserver(_ observer: AsyncRenderedImageObserver) {
        imageObservers.add(observer)
    }

    func removeImageObserver(_ observer: AsyncRenderedImageObserver) {
        imageObservers.remove(observer)
    }

    /// Forgets remembered render failures so the next render pass re-attempts the
    /// diagrams that previously failed. A render that exceeded the readiness
    /// timeout under load is transient and recoverable this way; a diagram with
    /// genuinely invalid syntax simply fails again. Invoked by the editor's manual
    /// "refresh rendered previews", which is the user's escape hatch for a diagram
    /// that never appeared — without it, a poisoned key stays blank until its
    /// source is edited.
    func retryFailedRenders() {
        failedKeys.removeAll()
    }

    private struct CacheKey: Hashable {
        let source: String
        let theme: String
        let pointSize: Int
    }

    /// Pending render keys waiting for the serial worker, and whether a
    /// render is currently running. Diagrams render one at a time so a
    /// document with many ` ```mermaid ` blocks doesn't spin up a swarm of
    /// offscreen WebKit views/windows at once. Failures are remembered so an
    /// invalid diagram isn't retried on every render pass.
    private var pendingKeys: [CacheKey] = []
    private var isRendering = false
    private var failedKeys: Set<CacheKey> = []

    /// Returns the cached image for the given source if available, otherwise
    /// enqueues an async render and returns `nil`. Subsequent passes after the
    /// render completes (via `imageDidBecomeAvailable`) will hit the cache.
    func image(for source: String, theme: Theme, pointSize: CGFloat) -> NSImage? {
        let key = CacheKey(source: source, theme: theme.rawValue, pointSize: Int(pointSize.rounded()))
        if let cached = cache.value(forKey: key) {
            return cached
        }
        // Don't re-enqueue a render that's queued, running, or known-bad.
        guard !inflight.contains(key), !pendingKeys.contains(key), !failedKeys.contains(key) else {
            return nil
        }
        pendingKeys.append(key)
        pumpRenderQueue()
        return nil
    }

    private func pumpRenderQueue() {
        guard !isRendering, !pendingKeys.isEmpty else { return }
        let key = pendingKeys.removeFirst()
        isRendering = true
        inflight.insert(key)
        Task { @MainActor in
            // Reset and pump from a defer so one render that returns abnormally
            // (e.g. a cancelled task) can never leave isRendering stuck true and
            // wedge the whole queue. The driver's awaits are timeout-bounded, so
            // renderAsync always returns, but the guarantee is cheap to make hard.
            defer {
                inflight.remove(key)
                isRendering = false
                pumpRenderQueue()
            }
            if let image = await renderAsync(key: key) {
                cache.insert(image, forKey: key)
                imageObservers.notifyImageDidBecomeAvailable()
            } else {
                // Remember the failure so we don't retry it every render pass;
                // the user editing the diagram source produces a new key.
                failedKeys.insert(key)
            }
        }
    }

    enum Theme: String {
        case dark
        case light

        static func resolve(from appearance: NSAppearance?) -> Theme {
            switch appearance?.bestMatch(from: [.darkAqua, .aqua]) {
            case .darkAqua?: return .dark
            default: return .light
            }
        }
    }

    private lazy var vendoredJS: String? = {
        guard let url = VendoredResource.url("mermaid.bundle", withExtension: "js"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }()

    private func renderAsync(key: CacheKey) async -> NSImage? {
        guard let vendoredJS else { return nil }
        let driver = MermaidWebViewDriver(
            html: MermaidDiagramHarness.html(source: key.source, theme: key.theme, vendoredJS: vendoredJS)
        )
        return await driver.run()
    }

    /// Cached self-contained `<svg>` markup, keyed on source + theme (an SVG is
    /// resolution-independent, so font size is irrelevant here). Used by the
    /// export pipeline to inline diagrams into HTML/PDF/PNG output rather than
    /// loading Mermaid from a CDN. LRU-bounded like the image cache.
    private let svgCache = LRUCache<String, String>(capacity: 64)

    /// Returns the rendered diagram as a self-contained `<svg>` string, driving
    /// an offscreen WebKit render the first time and caching the result.
    /// Returns `nil` when Mermaid fails (invalid syntax, JS error, timeout).
    func svg(for source: String, theme: Theme) async -> String? {
        let cacheKey = theme.rawValue + "\u{1}" + source
        if let cached = svgCache.value(forKey: cacheKey) {
            return cached
        }
        guard let vendoredJS else { return nil }
        let driver = MermaidWebViewDriver(
            html: MermaidDiagramHarness.html(source: source, theme: theme.rawValue, vendoredJS: vendoredJS)
        )
        guard let svg = await driver.runSVG() else { return nil }
        svgCache.insert(svg, forKey: cacheKey)
        return svg
    }
}

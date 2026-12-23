import AppKit

/// Renders Mermaid diagrams into `NSImage` from a markdown ` ```mermaid ` block's
/// source text. Mermaid requires a DOM (unlike MathJax, which the app ships as
/// a DOM-free JavaScriptCore bundle), so we vendor `mermaid.bundle.js` as an
/// IIFE that assigns the module to `window.mermaid`, then drive it inside an
/// offscreen WebKit view loaded entirely from `loadHTMLString` with the JS
/// inlined — no CDN, no runtime network, sandbox-safe.
///
/// The editor asks for a picture on each pass. One that is missing is drawn, and
/// then every registered editor makes one more pass to show it. Exports wait for
/// the diagram's `<svg>`. `DiagramStore` has the rules for both.
@MainActor
final class MermaidDiagramRenderer {
    static let shared = MermaidDiagramRenderer()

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

    private struct ImageKey: Hashable {
        let source: String
        let theme: Theme
        let pointSize: Int
    }

    private struct SVGKey: Hashable {
        let source: String
        let theme: Theme
    }

    private let images = DiagramStore<ImageKey, NSImage> { key in
        guard let driver = MermaidDiagramRenderer.driver(source: key.source, theme: key.theme) else { return .refused }
        return await driver.run()
    }

    /// An SVG has no resolution, so the size of the text does not matter here.
    private let drawings = DiagramStore<SVGKey, String> { key in
        guard let driver = MermaidDiagramRenderer.driver(source: key.source, theme: key.theme) else { return .refused }
        return await driver.runSVG()
    }

    /// Every document window registers, so a new picture reaches all of them.
    private let imageObservers = AsyncRenderedImageObserverRegistry()

    private init() {
        images.onDrawn = { [imageObservers] in imageObservers.notifyImageDidBecomeAvailable() }
    }

    func addImageObserver(_ observer: AsyncRenderedImageObserver) {
        imageObservers.add(observer)
    }

    func removeImageObserver(_ observer: AsyncRenderedImageObserver) {
        imageObservers.remove(observer)
    }

    /// Lets the next pass try again what could not be drawn. The manual refresh
    /// of the previews calls this.
    func retryFailedRenders() {
        images.forgetFailures()
        drawings.forgetFailures()
    }

    /// The picture if there is one. If not, it is drawn for a later pass.
    func image(for source: String, theme: Theme, pointSize: CGFloat) -> NSImage? {
        images.picture(for: ImageKey(source: source, theme: theme, pointSize: Int(pointSize.rounded())))
    }

    /// The diagram as a self-contained `<svg>`, for exports. Nil if it has a
    /// mistake, or if WebKit gave no answer.
    func svg(for source: String, theme: Theme) async -> String? {
        await drawings.drawnPicture(for: SVGKey(source: source, theme: theme))
    }

    private static let vendoredJS: String? = VendoredResource.url("mermaid.bundle", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    private static func driver(source: String, theme: Theme) -> MermaidWebViewDriver? {
        vendoredJS.map {
            MermaidWebViewDriver(
                html: MermaidDiagramHarness.html(source: source, theme: theme.rawValue, vendoredJS: $0)
            )
        }
    }
}

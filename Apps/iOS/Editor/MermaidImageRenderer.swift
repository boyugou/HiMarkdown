import MarkdownRender
import UIKit

/// Renders ```mermaid``` blocks to `UIImage` on iOS, as the Mac renderer does: the editor asks for
/// a picture on each pass, and is told when one that was missing has been drawn.
@MainActor
final class MermaidImageRenderer {
    static let shared = MermaidImageRenderer()

    /// Called when a missing diagram is there, so that the editor draws it.
    var onImageAvailable: (() -> Void)? {
        get { diagrams.onDrawn }
        set { diagrams.onDrawn = newValue }
    }

    private struct Key: Hashable {
        let source: String
        let theme: String

        init(source: String, dark: Bool) {
            self.source = source
            theme = dark ? "dark" : "light"
        }
    }

    private let diagrams = DiagramStore<Key, UIImage> { key in
        guard let vendoredJS = MermaidImageRenderer.vendoredJS else { return .refused }
        let html = MermaidDiagramHarness.html(
            source: key.source, theme: key.theme, vendoredJS: vendoredJS, transparentBackground: true
        )
        return await MermaidWebViewDriver(html: html).run()
    }

    private static let vendoredJS: String? = Bundle.main.url(forResource: "mermaid.bundle", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// The picture if there is one. If not, it is drawn for a later pass.
    func image(for source: String, dark: Bool) -> UIImage? {
        diagrams.picture(for: Key(source: source, dark: dark))
    }

    /// For an export, which cannot come back when the image is ready.
    func drawnImage(for source: String, dark: Bool) async -> UIImage? {
        await diagrams.drawnPicture(for: Key(source: source, dark: dark))
    }

    /// Lets the next pass try again what could not be drawn (manual refresh).
    func retryFailedRenders() {
        diagrams.forgetFailures()
    }
}

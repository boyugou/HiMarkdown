import Foundation
import MarkdownRender

extension DiagramRenderer {
    /// The one renderer of the app. Every document window registers with `observers`, so a new
    /// diagram reaches all of them.
    static let shared: DiagramRenderer = {
        let renderer = DiagramRenderer {
            guard let script = VendoredResource.url("mermaid.bundle", withExtension: "js") else { return nil }
            return try? String(contentsOf: script, encoding: .utf8)
        }
        renderer.onDrawn = { observers.notifyImageDidBecomeAvailable() }
        return renderer
    }()

    static let observers = AsyncRenderedImageObserverRegistry()
}

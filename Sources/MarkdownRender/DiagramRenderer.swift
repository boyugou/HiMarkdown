import Foundation

/// Draws ```` ```mermaid ```` blocks for the editors and the exports. Mermaid comes with the app,
/// so a diagram needs no network.
///
/// An editor asks for a picture on each pass. One that is missing is drawn, and `onDrawn` tells when
/// another pass can show it. An export waits. `DiagramStore` has the rules for both.
@MainActor
public final class DiagramRenderer {
    private struct Key: Hashable {
        let source: String
        let look: DiagramLook
    }

    private let diagrams: DiagramStore<Key, Diagram>
    /// What was shown last for a source. It stays until the diagram is drawn in the look of a new theme.
    private let shown = LRUCache<String, DiagramPicture>(capacity: 64)

    /// Called when a diagram that `picture(for:look:)` did not have is there.
    public var onDrawn: (() -> Void)? {
        get { diagrams.onDrawn }
        set { diagrams.onDrawn = newValue }
    }

    /// `script` gives the text of Mermaid's script. It is asked once, for the first diagram.
    public convenience init(script: @escaping () -> String?) {
        lazy var mermaid = script()
        self.init { source, look in
            guard let mermaid else { return .refused }
            return await DiagramWebView.draw(source, look: look, script: mermaid)
        }
    }

    init(draw: @escaping @MainActor (String, DiagramLook) async -> DiagramDrawing<Diagram>) {
        diagrams = DiagramStore { await draw($0.source, $0.look) }
    }

    /// The picture if there is one. If not, it is drawn for a later pass.
    public func picture(for source: String, look: DiagramLook) -> DiagramPicture? {
        if let picture = diagrams.picture(for: Key(source: source, look: look))?.picture {
            shown.insert(picture, forKey: source)
            return picture
        }
        return shown.value(forKey: source)
    }

    /// For an export, which cannot come back when the diagram is ready. Nil if the diagram has a
    /// mistake, or if WebKit gave no answer.
    public func diagram(for source: String, look: DiagramLook) async -> Diagram? {
        await diagrams.drawnPicture(for: Key(source: source, look: look))
    }

    /// Lets the next pass try again what could not be drawn.
    public func forgetFailures() {
        diagrams.forgetFailures()
    }
}

import MarkdownRender
import UIKit

/// Pictures, diagrams and formulas arrive after the text, and some of them hold the colors of the
/// theme. The page is drawn again when they arrive and when those colors change.
extension MarkdownEditorController {
    static let renderedImageAvailableNotification = Notification.Name("himarkdown.renderedImageAvailable")

    static func remotePictures(for settings: EditorRenderSettings) -> ((String) -> RemotePicture)? {
        settings.loadsRemoteImages ? { MarkdownRemoteImageLoader.shared.picture(for: $0) } : nil
    }

    @objc func renderedImageBecameAvailable() {
        renderAgain()
    }

    @objc func applicationWillEnterForeground() {
        DiagramRenderer.shared.forgetFailures()
        MathJaxSVGRenderer.shared.retryFailedRenders()
        // Appearance can flip while backgrounded (auto light/dark at sunset); the
        // table-grid cache omits appearance, so drop the baked-color caches before
        // re-rendering or a stale-appearance grid survives the foreground.
        renderer.invalidateBakedColorImageCaches()
        renderAgain()
    }

    /// Re-renders for an appearance flip: diagrams and the colors of drawn
    /// blocks are sampled per render.
    ///
    /// The table-grid raster bakes cell text and fill colors into the image and
    /// is cached under a key that omits appearance (cells + alignments + width +
    /// scale). Without dropping that cache a light/dark flip reuses the prior
    /// appearance's grid, so a non-zebra body row — drawn with the old dark text
    /// on a now-dark background — reads as blank. Invalidate the baked-color
    /// caches (table grid + block/inline math) so the next render re-rasterizes
    /// in the new appearance's colors, mirroring the macOS appearance refresh.
    func traitAppearanceChanged() {
        renderer.invalidateBakedColorImageCaches()
        renderAgain()
    }
}

extension MarkdownEditorController: AsyncRenderedImageObserver {
    func asyncRenderedImageDidBecomeAvailable() {
        renderAgain()
    }
}

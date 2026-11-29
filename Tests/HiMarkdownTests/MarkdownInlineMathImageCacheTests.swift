import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Inline-math glyphs are expensive to rasterize, so the renderer caches them by
/// (latex, point size, color) exactly as block math does. A repeat render of an
/// unchanged expression must be a cache hit (the same image instance), and an
/// appearance toggle must evict the cache so it re-bakes in the new colors.
@MainActor
final class MarkdownInlineMathImageCacheTests: XCTestCase {
    func testRepeatRenderReturnsCachedImageInstance() {
        let renderer = MarkdownAttributeRenderer()
        let color = NSColor.textColor
        // `x^2` uses the native-Unicode path (no MathJax run loop needed), so it
        // bakes deterministically in a headless test.
        guard let first = renderer.cachedInlineMathRendering(latex: "x^2", pointSize: 14, color: color) else {
            return XCTFail("inline math should bake to an image on the main thread")
        }
        guard let second = renderer.cachedInlineMathRendering(latex: "x^2", pointSize: 14, color: color) else {
            return XCTFail("second lookup should also return a rendering")
        }
        XCTAssertTrue(first.image === second.image, "the second render must reuse the cached image")
    }

    func testDifferentInputsDoNotCollide() {
        let renderer = MarkdownAttributeRenderer()
        let a = renderer.cachedInlineMathRendering(latex: "x^2", pointSize: 14, color: .textColor)
        let b = renderer.cachedInlineMathRendering(latex: "y^2", pointSize: 14, color: .textColor)
        let c = renderer.cachedInlineMathRendering(latex: "x^2", pointSize: 18, color: .textColor)
        XCTAssertNotNil(a)
        XCTAssertNotNil(b)
        XCTAssertNotNil(c)
        XCTAssertFalse(a?.image === b?.image, "different latex must not share an image")
        XCTAssertFalse(a?.image === c?.image, "different point size must not share an image")
    }

    func testAppearanceInvalidationEvictsCache() {
        let renderer = MarkdownAttributeRenderer()
        let color = NSColor.textColor
        guard let first = renderer.cachedInlineMathRendering(latex: "x^2", pointSize: 14, color: color) else {
            return XCTFail("inline math should bake")
        }
        renderer.invalidateBakedColorImageCaches()
        guard let afterClear = renderer.cachedInlineMathRendering(latex: "x^2", pointSize: 14, color: color) else {
            return XCTFail("inline math should re-bake after a cache clear")
        }
        XCTAssertFalse(first.image === afterClear.image, "appearance invalidation must drop the cached glyph")
    }
}

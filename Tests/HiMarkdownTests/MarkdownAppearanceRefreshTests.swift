import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An appearance (light/dark) change must invalidate the last render snapshot so
/// baked attachment images (mermaid diagrams, table grids) repaint with the new
/// appearance's colors instead of short-circuiting as "unchanged".
@MainActor
final class MarkdownAppearanceRefreshTests: XCTestCase {
    func testAppearanceRefreshClearsRenderSnapshot() {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        container.updateText("| A | B |\n|---|---|\n| 1 | 2 |")
        container.applyMarkdownRendering(preservingSelection: false)
        XCTAssertNotNil(container.lastRenderedSnapshot, "a render should populate the snapshot")

        container.refreshRenderingForAppearanceChange()
        XCTAssertNil(
            container.lastRenderedSnapshot,
            "appearance refresh must clear the snapshot so the next render is not skipped"
        )
    }

    /// The table-grid cache key omits appearance (colors are baked into the
    /// raster), so clearing the render snapshot alone is not enough: a re-render
    /// after an appearance toggle would re-hit the cache and return the prior
    /// appearance's image. The refresh must drop the baked-color caches.
    func testAppearanceRefreshClearsBakedColorImageCaches() {
        let renderer = MarkdownAttributeRenderer()
        let cells = [["A", "B"], ["-", "-"], ["1", "2"]]
        let alignments: [MarkdownColumnAlignment] = [.none, .none]
        let first = renderer.tableGridImage(cells: cells, alignments: alignments, contentWidth: 400)
        XCTAssertNotNil(first, "a table should rasterize")
        let key = MarkdownTableGridImageCache.Key(cells: cells, alignments: alignments, contentWidth: 400)
        XCTAssertNotNil(renderer.tableGridImageCache.image(for: key), "the grid should be cached")

        renderer.invalidateBakedColorImageCaches()
        XCTAssertNil(
            renderer.tableGridImageCache.image(for: key),
            "appearance refresh must evict the baked-color table raster"
        )
    }
}

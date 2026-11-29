import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownBlockMathImageCacheTests: XCTestCase {
    func testKeyDistinguishesLatexPointSizeAndColor() {
        let base = MarkdownBlockMathImageCache.Key(latex: "x", pointSize: 20, color: .black)
        XCTAssertEqual(base, MarkdownBlockMathImageCache.Key(latex: "x", pointSize: 20, color: .black))
        XCTAssertNotEqual(base, MarkdownBlockMathImageCache.Key(latex: "y", pointSize: 20, color: .black))
        XCTAssertNotEqual(base, MarkdownBlockMathImageCache.Key(latex: "x", pointSize: 21, color: .black))
        XCTAssertNotEqual(base, MarkdownBlockMathImageCache.Key(latex: "x", pointSize: 20, color: .white))
    }

    func testStoresAndEvictsLeastRecentlyUsed() {
        let cache = MarkdownBlockMathImageCache(capacity: 2)
        let a = MarkdownBlockMathImageCache.Key(latex: "a", pointSize: 10, color: .black)
        let b = MarkdownBlockMathImageCache.Key(latex: "b", pointSize: 10, color: .black)
        let c = MarkdownBlockMathImageCache.Key(latex: "c", pointSize: 10, color: .black)
        let (imgA, imgB, imgC) = (NSImage(), NSImage(), NSImage())
        cache.insert(imgA, for: a)
        cache.insert(imgB, for: b)
        _ = cache.image(for: a)          // touch a so b is now least-recent
        cache.insert(imgC, for: c)       // evicts b
        XCTAssertTrue(cache.image(for: a) === imgA)
        XCTAssertNil(cache.image(for: b))
        XCTAssertTrue(cache.image(for: c) === imgC)
    }

    /// A native (non-MathJax) scalar body renders without a run loop, so the
    /// renderer's cache returns the identical instance on a repeat call and a
    /// distinct one when an input changes.
    func testRendererReusesCachedImageForUnchangedInputs() throws {
        let renderer = MarkdownAttributeRenderer()
        let first = try XCTUnwrap(renderer.cachedBlockMathImage(latex: "x", pointSize: 24, color: .black))
        let second = try XCTUnwrap(renderer.cachedBlockMathImage(latex: "x", pointSize: 24, color: .black))
        XCTAssertTrue(first === second, "same inputs should hit the cache and reuse the image")

        let differentBody = renderer.cachedBlockMathImage(latex: "y", pointSize: 24, color: .black)
        XCTAssertFalse(first === differentBody, "a changed body must re-render, not reuse")
    }
}

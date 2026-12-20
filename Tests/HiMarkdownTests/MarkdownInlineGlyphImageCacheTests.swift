import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Emoji (`:shortcode:`) and ruby (`<ruby>`) inline glyphs are rasterized like
/// inline math, so the renderer caches them by their pure inputs. A repeat
/// render of an unchanged glyph must be a cache hit (the same image instance),
/// distinct inputs must not collide, and an appearance toggle must evict the
/// cache (ruby bakes the resolved text color).
@MainActor
final class MarkdownInlineGlyphImageCacheTests: XCTestCase {
    func testEmojiRepeatRenderReturnsCachedImageInstance() {
        let renderer = MarkdownAttributeRenderer()
        guard let first = renderer.cachedEmojiRendering(emoji: "😀", pointSize: 14),
              let second = renderer.cachedEmojiRendering(emoji: "😀", pointSize: 14) else {
            return XCTFail("emoji should bake to an image on the main thread")
        }
        XCTAssertTrue(first.image === second.image, "the second render must reuse the cached image")
    }

    func testEmojiDifferentInputsDoNotCollide() {
        let renderer = MarkdownAttributeRenderer()
        let a = renderer.cachedEmojiRendering(emoji: "😀", pointSize: 14)
        let b = renderer.cachedEmojiRendering(emoji: "🎉", pointSize: 14)
        let c = renderer.cachedEmojiRendering(emoji: "😀", pointSize: 22)
        XCTAssertNotNil(a); XCTAssertNotNil(b); XCTAssertNotNil(c)
        XCTAssertFalse(a?.image === b?.image, "different emoji must not share an image")
        XCTAssertFalse(a?.image === c?.image, "different point size must not share an image")
    }

    func testRubyRepeatRenderReturnsCachedImageInstance() {
        let renderer = MarkdownAttributeRenderer()
        guard let first = renderer.cachedRubyRendering(base: "漢字", reading: "かんじ", pointSize: 14, color: .textColor),
              let second = renderer.cachedRubyRendering(base: "漢字", reading: "かんじ", pointSize: 14, color: .textColor)
        else {
            return XCTFail("ruby should bake to an image on the main thread")
        }
        XCTAssertTrue(first.image === second.image, "the second render must reuse the cached image")
    }

    func testRubyDifferentInputsDoNotCollide() {
        let renderer = MarkdownAttributeRenderer()
        let a = renderer.cachedRubyRendering(base: "漢字", reading: "かんじ", pointSize: 14, color: .textColor)
        let b = renderer.cachedRubyRendering(base: "漢字", reading: "かに", pointSize: 14, color: .textColor)
        XCTAssertNotNil(a); XCTAssertNotNil(b)
        XCTAssertFalse(a?.image === b?.image, "different reading must not share an image")
    }

    func testEmojiAndRubyDoNotCollideInTheSharedCache() {
        let renderer = MarkdownAttributeRenderer()
        let emoji = renderer.cachedEmojiRendering(emoji: "😀", pointSize: 14)
        let ruby = renderer.cachedRubyRendering(base: "😀", reading: "x", pointSize: 14, color: .textColor)
        XCTAssertNotNil(emoji); XCTAssertNotNil(ruby)
        XCTAssertFalse(emoji?.image === ruby?.image, "emoji and ruby keys are distinct even with overlapping text")
    }

    func testAppearanceInvalidationEvictsCache() {
        let renderer = MarkdownAttributeRenderer()
        guard let first = renderer.cachedRubyRendering(base: "漢字", reading: "かんじ", pointSize: 14, color: .textColor)
        else {
            return XCTFail("ruby should bake")
        }
        renderer.invalidateBakedColorImageCaches()
        guard let afterClear = renderer
            .cachedRubyRendering(base: "漢字", reading: "かんじ", pointSize: 14, color: .textColor) else {
            return XCTFail("ruby should re-bake after a cache clear")
        }
        XCTAssertFalse(first.image === afterClear.image, "appearance invalidation must drop the cached glyph")
    }
}

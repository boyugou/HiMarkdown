import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownBulletRenderingTests: XCTestCase {
    func testTopLevelUnorderedMarkerProducesDepthZeroBullet() {
        let source = "- 123\nPlain"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let glyph = rendered.attribute(.hiMarkdownBulletGlyph, at: 0, effectiveRange: nil) as? MarkdownBulletGlyph

        XCTAssertNotNil(glyph)
        XCTAssertEqual(glyph?.depth, 0)
    }

    func testChildUnderAWideOrderedMarkerProducesDepthOneBullet() {
        let source = "99. Parent\n    - 123\n\nPlain"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerLocation = (source as NSString).range(of: "- 123").location
        let glyph = rendered.attribute(
            .hiMarkdownBulletGlyph,
            at: markerLocation,
            effectiveRange: nil
        ) as? MarkdownBulletGlyph

        XCTAssertNotNil(glyph)
        XCTAssertEqual(glyph?.depth, 1)
    }

    func testDeepNestingCyclesBulletMarkerShapeEveryThreeLevels() {
        // The marker shape cycles disc(0) -> ring(1) -> square(2) every three
        // nesting levels (the common nested-list convention), so a 4th/5th level
        // is a distinct marker rather than another square.
        let source = "- L1\n  - L2\n    - L3\n      - L4\n        - L5\nPlain"
        let ns = source as NSString
        let caret = ns.range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func depth(beforeLabel label: String) -> Int? {
            let markerRange = ns.range(of: "- " + label)
            guard markerRange.location != NSNotFound else { return nil }
            return (rendered.attribute(
                .hiMarkdownBulletGlyph,
                at: markerRange.location,
                effectiveRange: nil
            ) as? MarkdownBulletGlyph)?.depth
        }

        XCTAssertEqual(depth(beforeLabel: "L1"), 0, "level 1 -> disc")
        XCTAssertEqual(depth(beforeLabel: "L2"), 1, "level 2 -> ring")
        XCTAssertEqual(depth(beforeLabel: "L3"), 2, "level 3 -> square")
        XCTAssertEqual(depth(beforeLabel: "L4"), 0, "level 4 cycles back to disc")
        XCTAssertEqual(depth(beforeLabel: "L5"), 1, "level 5 -> ring")
    }

    func testBulletGlyphStaysFrozenWhenLineActive() {
        // Frozen render: the bullet glyph replaces the `-` marker even when the
        // caret is on the line, so editing never flips it back
        // to raw source.
        let source = "- 123"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 2, length: 0)]
        )
        let glyph = rendered.attribute(.hiMarkdownBulletGlyph, at: 0, effectiveRange: nil) as? MarkdownBulletGlyph

        XCTAssertNotNil(glyph)
    }

    func testBulletGlyphUsesThemeSecondaryTextColor() {
        let source = "- 123\nPlain"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let glyph = rendered.attribute(.hiMarkdownBulletGlyph, at: 0, effectiveRange: nil) as? MarkdownBulletGlyph

        XCTAssertEqual(glyph?.color, palette.color(.secondaryText))
    }

    func testRendererPreservesSourceTextForUnorderedLists() {
        let source = "- one\n  - two\nPlain"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source)
    }
}

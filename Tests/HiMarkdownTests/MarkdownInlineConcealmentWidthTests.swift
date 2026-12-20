import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Concealed inline markup must collapse to negligible laid-out width, and an
/// inline-image glyph carrier (math/emoji/ruby) must keep its full reserved
/// width even though its source range is also a concealed markup range.
///
/// Both invariants protect the spacing of text that follows a rendered inline
/// construct: a long concealed link target must not leave a visible gap, and a
/// rendered inline-math image must not let the following space slide underneath
/// it.
@MainActor
final class MarkdownInlineConcealmentWidthTests: XCTestCase {
    /// The laid-out width of the concealed `$…$` source range must be at least
    /// the math image's own width, so the following space is positioned past
    /// the image rather than underneath its right edge.
    func testConcealedInlineMathReservesAtLeastImageWidth() throws {
        let source = "ab $E=mc^2$ cd"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])
        let mathRange = (source as NSString).range(of: "$E=mc^2$")

        let glyph = try XCTUnwrap(
            rendered.attribute(
                .hiMarkdownInlineImageGlyph,
                at: mathRange.location,
                effectiveRange: nil
            ) as? MarkdownInlineImageGlyph
        )
        let laidOutWidth = rendered.attributedSubstring(from: mathRange).size().width
        XCTAssertGreaterThanOrEqual(
            laidOutWidth,
            glyph.drawSize.width,
            "concealed inline-math source must reserve at least the image width so following text is not drawn under the image"
        )
    }

    /// With a space after inline math, the math's laid-out footprint equals the
    /// rendered image width — the source space then renders as exactly one space,
    /// matching native math rendering (no doubled gap from a hidden trailing pad).
    func testInlineMathFollowedBySpaceAddsNoExtraGapBeyondImage() throws {
        let source = "ab $E=mc^2$ cd"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])
        let mathRange = (source as NSString).range(of: "$E=mc^2$")
        let glyph = try XCTUnwrap(
            rendered.attribute(
                .hiMarkdownInlineImageGlyph,
                at: mathRange.location,
                effectiveRange: nil
            ) as? MarkdownInlineImageGlyph
        )
        let laidOutWidth = rendered.attributedSubstring(from: mathRange).size().width
        XCTAssertEqual(
            laidOutWidth, glyph.drawSize.width, accuracy: 1.0,
            "math followed by a space must occupy exactly the image width so the space is not doubled"
        )
    }

    /// When punctuation (not whitespace) follows inline math, a small gap is kept
    /// so the image does not visually butt against the next glyph.
    func testInlineMathFollowedByPunctuationKeepsSmallGap() throws {
        let source = "ab $E=mc^2$, cd"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])
        let mathRange = (source as NSString).range(of: "$E=mc^2$")
        let glyph = try XCTUnwrap(
            rendered.attribute(
                .hiMarkdownInlineImageGlyph,
                at: mathRange.location,
                effectiveRange: nil
            ) as? MarkdownInlineImageGlyph
        )
        let laidOutWidth = rendered.attributedSubstring(from: mathRange).size().width
        XCTAssertGreaterThan(
            laidOutWidth, glyph.drawSize.width + 1.0,
            "math followed by punctuation keeps a small separating gap"
        )
    }

    /// A long concealed link target collapses to effectively zero laid-out
    /// width, regardless of how many characters the target has.
    func testConcealedLinkTargetMarkupHasNegligibleWidth() {
        let source = "ab [link](https://example.com/some/long/path) cd"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])
        let markupRange = (source as NSString).range(of: "](https://example.com/some/long/path)")

        let laidOutWidth = rendered.attributedSubstring(from: markupRange).size().width
        XCTAssertLessThan(
            laidOutWidth,
            1.0,
            "concealed link target markup must not leave a visible gap after the link text"
        )
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The badge pattern `[![alt](img)](href)`: an image that is the entire content
/// of a wrapping link. The inner image is dropped by `parseSpans` containment
/// dedup, so it is recovered by `linkedImageSpans` and painted as a preview
/// glyph by `renderLinkedImages`, while the wrapping link still drives
/// click-to-open via its `contentRange`.
final class MarkdownLinkedImageTests: XCTestCase {
    private let onePixelPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    private func linkedImages(_ source: String) -> [MarkdownParser.LinkedImage] {
        let parser = MarkdownParser()
        let blocks = parser.parse(source).blocks
        return parser.linkedImageSpans(source, blocks: blocks)
    }

    func testRecognizesBadgePatternAndPairsHref() {
        let source = "[![alt](https://example.com/i.png)](https://example.com/page)"
        let linked = linkedImages(source)
        XCTAssertEqual(linked.count, 1)
        XCTAssertEqual(linked.first?.href, "https://example.com/page")
        guard case let .image(altText, destination, _)? = linked.first?.image.kind else {
            return XCTFail("expected an image span")
        }
        XCTAssertEqual(altText, "alt")
        XCTAssertEqual(destination, "https://example.com/i.png")
    }

    func testInnerImageSourceRangeEqualsLinkContentRange() {
        let source = "[![alt](img.png)](page)"
        guard let linked = linkedImages(source).first else { return XCTFail("no linked image") }
        XCTAssertTrue(NSEqualRanges(linked.image.sourceRange, linked.link.contentRange))
    }

    func testPlainLinkWithTextIsNotALinkedImage() {
        XCTAssertTrue(linkedImages("[just text](https://example.com)").isEmpty)
    }

    func testLinkWithMixedContentIsNotALinkedImage() {
        // An image plus trailing text inside the link is not a sole-image badge.
        XCTAssertTrue(linkedImages("[![a](i.png) caption](page)").isEmpty)
    }

    func testBareImageWithoutWrappingLinkIsNotALinkedImage() {
        XCTAssertTrue(linkedImages("![a](i.png)").isEmpty)
    }

    func testReferenceStyleBadgeIsRecognized() {
        let source = """
        [![alt][img]][page]

        [img]: https://example.com/i.png
        [page]: https://example.com/page
        """
        let linked = linkedImages(source)
        XCTAssertEqual(linked.count, 1)
        XCTAssertEqual(linked.first?.href, "https://example.com/page")
    }

    func testSourceOrderedLinkedImagesSortsByWrappingLinkRange() {
        let source = """
        [![first](1.png)](first)
        [![second](2.png)](second)
        [![third](3.png)](third)
        """
        let linked = linkedImages(source)
        XCTAssertEqual(linked.count, 3)

        let shuffled = [linked[2], linked[0], linked[1]]
        let ordered = MarkdownParser.sourceOrderedLinkedImages(shuffled)

        XCTAssertEqual(ordered.map(\.href), ["first", "second", "third"])
        XCTAssertEqual(shuffled.map(\.href), ["third", "first", "second"])
    }

    func testBadgeInsideCodeFenceIsExcluded() {
        let source = """
        ```
        [![alt](i.png)](page)
        ```
        """
        XCTAssertTrue(linkedImages(source).isEmpty)
    }

    func testBadgeInsideInlineCodeIsExcluded() {
        // Inline code binds tighter than the link/image syntax (CommonMark), so a
        // badge pattern wrapped in `` `…` `` must render verbatim, not as an image.
        XCTAssertTrue(linkedImages("`[![alt](i.png)](page)`").isEmpty)
    }

    func testBadgeStraddlingInlineCodeBoundaryIsExcluded() {
        // The wrapping link opens inside an inline code span and closes outside;
        // it overlaps without fully containing the code, so the code span wins.
        XCTAssertTrue(linkedImages("`x [![alt](i.png)`](page)").isEmpty)
    }

    @MainActor
    func testRendererPaintsInnerImageAndConcealsWrappingMarkup() {
        let renderer = MarkdownAttributeRenderer()
        let source = "[![alt](\(onePixelPNG))](https://example.com/page)"
        // No active range, so the link is concealed and the badge renders.
        let rendered = renderer.render(source, width: 600, activeRanges: [])

        var foundPreview = false
        rendered.enumerateAttribute(.hiMarkdownImagePreview, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value is MarkdownImagePreview { foundPreview = true }
        }
        XCTAssertTrue(foundPreview, "linked image should render as an image preview glyph")

        // The wrapping link's leading `[` is concealed (clear foreground).
        let leadingColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(leadingColor, NSColor.clear)
    }

    @MainActor
    func testRendererShowsSourceWhenLinkIsFocused() {
        let renderer = MarkdownAttributeRenderer()
        let source = "[![alt](\(onePixelPNG))](https://example.com/page)"
        // Caret inside the link reveals the source; no preview glyph is painted.
        let rendered = renderer.render(source, width: 600, activeRanges: [NSRange(location: 1, length: 0)])

        var foundPreview = false
        rendered.enumerateAttribute(.hiMarkdownImagePreview, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value is MarkdownImagePreview { foundPreview = true }
        }
        XCTAssertFalse(foundPreview, "focused link should reveal source rather than the badge image")
    }
}

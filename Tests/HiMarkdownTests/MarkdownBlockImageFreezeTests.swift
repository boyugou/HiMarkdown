import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A sole-line block image is a frozen presentation: it stays rendered with the
/// caret inside (a click never collapses it to `![alt](url)` and jolts the page)
/// and its line is tagged so the caret steps out. Inline images, and block
/// images whose source fails to load, keep revealing their source for editing.
@MainActor
final class MarkdownBlockImageFreezeTests: XCTestCase {
    /// A 1×1 transparent PNG as a base64 data URL — decodes headlessly.
    private let onePixelPNG =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    private func altLocation(in source: String) -> Int {
        (source as NSString).range(of: "pic").location
    }

    func testSoleLineBlockImageStaysFrozenWhenCaretInside() {
        let source = "Above\n\n![pic](\(onePixelPNG))\n\nBelow"
        let imageMarkupStart = (source as NSString).range(of: "![pic]").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 600,
            activeRanges: [NSRange(location: imageMarkupStart + 2, length: 0)]
        )
        let alt = altLocation(in: source)
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownImagePreview, at: alt, effectiveRange: nil),
            "the block image stays rendered with the caret inside it"
        )
        let frozen = rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: alt, effectiveRange: nil) as? Bool
        XCTAssertEqual(frozen, true, "the block image line is frozen so the caret steps out")
    }

    func testInlineImageStillRevealsAndIsNotFrozen() {
        // An image within prose is inline: it is not a frozen block, so the line
        // carries no frozen tag and the source reveals on caret as before.
        let source = "text ![pic](\(onePixelPNG)) more"
        let alt = altLocation(in: source)
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 600,
            activeRanges: [NSRange(location: alt, length: 0)]
        )
        XCTAssertNil(
            rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: alt, effectiveRange: nil),
            "inline images are not frozen"
        )
    }

    func testBrokenBlockImageRevealsSourceForFixing() {
        // A block image whose URL doesn't load has no preview, so it must stay
        // revealable source — not a frozen blank — so the user can fix the URL.
        let source = "Above\n\n![pic](does-not-exist.png)\n\nBelow"
        let alt = altLocation(in: source)
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 600,
            activeRanges: [NSRange(location: alt, length: 0)]
        )
        XCTAssertNil(
            rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: alt, effectiveRange: nil),
            "a broken block image is not frozen"
        )
        XCTAssertNil(
            rendered.attribute(.hiMarkdownImagePreview, at: alt, effectiveRange: nil),
            "a broken block image installs no preview"
        )
    }
}

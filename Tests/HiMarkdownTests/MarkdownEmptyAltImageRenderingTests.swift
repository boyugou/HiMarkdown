import XCTest
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

/// An empty-alt image (`![](path)`) has no alt character to carry the preview
/// and no badge text to fall back to. The renderer attaches the preview to the
/// opening `!` instead; when no preview is available, the markup stays
/// revealed so the construct never renders as nothing.
final class MarkdownEmptyAltImageRenderingTests: XCTestCase {
    func testResolvableEmptyAltImageAttachesPreviewToOpeningBang() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("im.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: imageURL)

        let source = "![](im.png) tail\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, imageBaseURL: directory)

        XCTAssertEqual(rendered.string, source, "source fidelity")
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownImagePreview, at: 0, effectiveRange: nil),
            "the opening ! carries the preview"
        )
    }

    func testUnresolvableEmptyAltImageKeepsMarkupVisible() throws {
        let source = "![](missing.png) tail\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source, "source fidelity")
        XCTAssertNil(rendered.attribute(.hiMarkdownImagePreview, at: 0, effectiveRange: nil))
        for location in [0, 1, 3] { // `!`, `[`, inside `](missing.png)`
            let font = try XCTUnwrap(rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
            XCTAssertGreaterThan(font.pointSize, 1, "markup at \(location) stays visible, not concealed")
        }
    }

    func testNonEmptyAltImageKeepsAltCarrier() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("im.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: imageURL)

        let source = "![alt](im.png)\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, imageBaseURL: directory)
        let altLocation = (source as NSString).range(of: "alt").location

        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownImagePreview, at: altLocation, effectiveRange: nil),
            "non-empty alt keeps its first character as the carrier"
        )
        XCTAssertNil(rendered.attribute(.hiMarkdownImagePreview, at: 0, effectiveRange: nil))
    }
}

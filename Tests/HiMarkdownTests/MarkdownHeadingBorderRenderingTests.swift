import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownHeadingBorderRenderingTests: XCTestCase {
    func testH1ForegroundColorStaysLabelColor() {
        let source = "# Title\n\nBody"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        // The "T" of "Title" sits after "# " (location 2).
        let titleLocation = (source as NSString).range(of: "Title").location
        let color = rendered.attribute(.foregroundColor, at: titleLocation, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.labelColor)
    }

    func testRenderedStringEqualsSource() {
        let source = "# H1\n\n## H2\n\nBody"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        XCTAssertEqual(rendered.string, source)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A concealed alert callout carries a larger trailing margin on its last line so
/// consecutive callouts read as separate cards. The tinted background band stops
/// at the text (excluding this margin), turning it into a visible gap between
/// callouts instead of one continuous tinted column.
final class MarkdownAlertSpacingTests: XCTestCase {
    func testConcealedAlertHasTrailingSeparatorMargin() throws {
        let source = "Intro paragraph.\n\n> [!NOTE]\n> First line.\n> Last line of the note.\n\n> [!TIP]\n> Another callout.\n"
        let ns = source as NSString
        // Caret far away so both alerts are concealed (callout-styled).
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: 0, length: 0)]
        )

        let lastBodyLine = ns.range(of: "Last line of the note.")
        let lastPara = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: lastBodyLine.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        let firstBodyLine = ns.range(of: "First line.")
        let firstPara = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: firstBodyLine.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)

        XCTAssertGreaterThan(lastPara.paragraphSpacing, 12, "the callout's last line gets a separator margin")
        XCTAssertGreaterThan(
            lastPara.paragraphSpacing,
            firstPara.paragraphSpacing,
            "the trailing margin is larger than the interior line spacing, so the callout stays tight but separates from the next"
        )
    }
}

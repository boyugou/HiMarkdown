import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An alert nested inside a blockquote (`> > [!WARNING]`) renders as a full
/// callout header: an icon replaces `[`, `!` and `]` conceal, and the KIND text
/// is bold-accented — the same "icon KIND" presentation as a top-level callout,
/// instead of the literal `[!WARNING]`. (The tinted band + accent bar are painted
/// by `drawBlockListNestedAlertBackgrounds`.)
final class MarkdownNestedAlertCalloutTests: XCTestCase {
    private let source = "> Outer.\n>\n> > [!WARNING]\n> > Body of the nested alert.\n"

    func testNestedAlertShowsIconAndConcealsBrackets() throws {
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let bracket = ns.range(of: "[!WARNING]")
        let open = bracket.location           // [
        let bang = open + 1                    // !
        let close = NSMaxRange(bracket) - 1    // ]

        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownInlineImageGlyph, at: open, effectiveRange: nil),
            "the `[` carries the callout icon"
        )
        func concealed(_ at: Int) -> Bool {
            let color = rendered.attribute(.foregroundColor, at: at, effectiveRange: nil) as? NSColor
            let font = rendered.attribute(.font, at: at, effectiveRange: nil) as? NSFont
            return (color?.alphaComponent ?? 1) == 0 || (font?.pointSize ?? 99) < 1
        }
        XCTAssertTrue(concealed(bang), "`!` conceals")
        XCTAssertTrue(concealed(close), "`]` conceals")

        // The KIND text is bold-accented (the callout label).
        let kindLoc = ns.range(of: "WARNING").location
        let font = try XCTUnwrap(rendered.attribute(.font, at: kindLoc, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold), "the KIND label is bold")
    }

    func testEditingNestedAlertMarkerShowsTheLiteralDirective() {
        let marker = (source as NSString).range(of: "[!WARNING]")
        let caret = NSRange(location: NSMaxRange(marker), length: 0)
        let rendered = MarkdownAttributeRenderer().render(source, width: 700, activeRanges: [caret])

        XCTAssertNil(rendered.attribute(.hiMarkdownInlineImageGlyph, at: marker.location, effectiveRange: nil))
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: marker.location, effectiveRange: nil) as? NSColor,
            .clear
        )
        XCTAssertEqual(rendered.string, source)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Decorated leaf spans (strikethrough, highlight, emoji, footnote refs,
/// sub/superscript) nested inside emphasis must keep rendering: they have no
/// nested-reapplication channel, so containment dedup exempts them and the
/// inline pass styles them inside the wrapper — matching the HTML export,
/// which emits `<strong><del>…</del></strong>` for `**~~x~~**`.
final class MarkdownNestedDecoratedSpanRenderingTests: XCTestCase {
    func testStrikethroughInsideBoldRendersStrikeAndConcealsTildes() throws {
        let source = "**~~gone~~** tail\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let strike = rendered.attribute(.strikethroughStyle, at: ns.range(of: "gone").location, effectiveRange: nil)
        XCTAssertNotNil(strike, "the nested ~~ span still strikes its content")
        let tildeFont = try XCTUnwrap(
            rendered.attribute(.font, at: ns.range(of: "~~gone").location, effectiveRange: nil) as? NSFont
        )
        XCTAssertLessThan(tildeFont.pointSize, 1, "the nested span's tildes conceal like any markup")
    }

    func testHighlightInsideBoldKeepsItsBackground() throws {
        let source = "**==hl==** tail\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownHighlight, at: ns.range(of: "hl").location, effectiveRange: nil),
            "the nested highlight still paints its background"
        )
    }

    func testEmojiShortcodeInsideBoldSurvivesParsing() {
        let parsed = MarkdownParser().parse("**:smile:** tail\n")
        XCTAssertTrue(
            parsed.spans.contains { if case .emoji = $0.kind { return true }; return false },
            "the emoji span survives containment dedup inside the bold span"
        )
    }

    func testFootnoteReferenceInsideBoldSurvivesParsing() {
        let parsed = MarkdownParser().parse("**[^1]** tail\n\n[^1]: note\n")
        XCTAssertTrue(
            parsed.spans.contains { if case .footnoteReference = $0.kind { return true }; return false }
        )
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Emphasis inside a heading must keep the heading's font size: replacing the
/// font with a body-size emphasis font visibly shrinks the word mid-heading.
/// Body-text emphasis keeps the theme's exact emphasis fonts.
final class MarkdownHeadingInlineEmphasisRenderingTests: XCTestCase {
    private func font(at location: Int, in rendered: NSAttributedString) throws -> NSFont {
        try XCTUnwrap(rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
    }

    func testBoldInsideHeadingKeepsHeadingFontSize() throws {
        let source = "# Title with **bold** end\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let headingFont = try font(at: ns.range(of: "Title").location, in: rendered)
        let boldFont = try font(at: ns.range(of: "bold").location, in: rendered)

        XCTAssertEqual(boldFont.pointSize, headingFont.pointSize, "bold inside a heading keeps the heading size")
        XCTAssertTrue(boldFont.fontDescriptor.symbolicTraits.contains(.bold), "the run still renders bold")
    }

    func testItalicInsideHeadingKeepsHeadingFontSizeAndWeight() throws {
        let source = "## Title with *italic* end\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let headingFont = try font(at: ns.range(of: "Title").location, in: rendered)
        let italicFont = try font(at: ns.range(of: "italic").location, in: rendered)

        XCTAssertEqual(italicFont.pointSize, headingFont.pointSize)
        XCTAssertTrue(italicFont.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertTrue(
            italicFont.fontDescriptor.symbolicTraits.contains(.bold),
            "the heading's weight survives the italic merge"
        )
    }

    func testBoldInsideBlockquoteKeepsDimmedQuoteColor() throws {
        // Emphasis must not pop out of a dimmed context: the bold run keeps
        // the quote's secondary color instead of full-strength text color.
        let source = "> some **bold** text\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let quoteColor = try XCTUnwrap(
            rendered.attribute(.foregroundColor, at: ns.range(of: "some").location, effectiveRange: nil) as? NSColor
        )
        let boldColor = try XCTUnwrap(
            rendered.attribute(.foregroundColor, at: ns.range(of: "bold").location, effectiveRange: nil) as? NSColor
        )
        XCTAssertEqual(boldColor, quoteColor)
    }

    func testBodyEmphasisKeepsThemeFonts() throws {
        // Body-size runs must keep the exact theme emphasis fonts (semibold,
        // not a trait-merged bold) so this fix changes nothing outside headings.
        let source = "plain **bold** and *italic* text\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let plainFont = try font(at: 0, in: rendered)
        let boldFont = try font(at: ns.range(of: "bold").location, in: rendered)
        let italicFont = try font(at: ns.range(of: "italic").location, in: rendered)

        XCTAssertEqual(boldFont.pointSize, plainFont.pointSize)
        XCTAssertEqual(italicFont.pointSize, plainFont.pointSize)
        XCTAssertTrue(italicFont.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertGreaterThan(
            boldFont.fontDescriptor.object(forKey: .traits)
                .flatMap { ($0 as? [NSFontDescriptor.TraitKey: Any])?[.weight] as? CGFloat } ?? 0,
            0,
            "bold body text renders above regular weight"
        )
    }
}

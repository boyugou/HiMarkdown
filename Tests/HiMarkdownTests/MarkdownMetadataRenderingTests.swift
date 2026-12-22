import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownMetadataRenderingTests: XCTestCase {
    private let systemMetadataTextColor = ThemePalette(theme: .system).color(.secondaryText).withAlphaComponent(0.82)

    func testRendererThemesTableOfContentsDirectiveBackground() {
        let source = "[TOC]"
        let theme = EditorTheme(
            name: "TOC Test",
            colors: [
                ThemeColorToken.accent.rawValue: "#3355AA",
                ThemeColorToken.codeBackground.rawValue: "#112233",
            ]
        )
        let palette = ThemePalette(theme: theme)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)

        let foreground = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let background = rendered.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(foreground, palette.color(.accent))
        XCTAssertEqual(background, palette.color(.codeBackground).withAlphaComponent(0.55))
    }

    func testRendererDeemphasizesReferenceDefinitionsAsMetadata() {
        let source = """
        Read [Docs][] today.

        [docs]: docs/topic.md "Docs"
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let definitionLocation = (source as NSString).range(of: "[docs]:").location
        let color = rendered.attribute(.foregroundColor, at: definitionLocation, effectiveRange: nil) as? NSColor
        let font = try! XCTUnwrap(rendered.attribute(.font, at: definitionLocation, effectiveRange: nil) as? NSFont)

        XCTAssertEqual(rendered.string, source)
        XCTAssertEqual(color, systemMetadataTextColor)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererDeemphasizesFrontMatterAsMetadata() {
        let source = """
        ---
        title: Draft
        ---
        # Body
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let titleLocation = (source as NSString).range(of: "title").location
        let color = rendered.attribute(.foregroundColor, at: titleLocation, effectiveRange: nil) as? NSColor
        let font = try! XCTUnwrap(rendered.attribute(.font, at: titleLocation, effectiveRange: nil) as? NSFont)

        XCTAssertEqual(rendered.string, source)
        XCTAssertEqual(color, systemMetadataTextColor)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererThemesFrontMatterMetadataColor() {
        let source = """
        ---
        title: Draft
        ---
        # Body
        """
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)
        let titleLocation = (source as NSString).range(of: "title").location
        let color = rendered.attribute(.foregroundColor, at: titleLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, palette.color(.secondaryText).withAlphaComponent(0.82))
    }

    func testRendererConcealsInactiveFrontMatterDelimiters() {
        let source = """
        ---
        title: Draft
        ---
        # Body
        """
        let bodyLocation = (source as NSString).range(of: "Body").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )
        let openingDelimiterColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let titleColor = rendered.attribute(
            .foregroundColor,
            at: (source as NSString).range(of: "title").location,
            effectiveRange: nil
        ) as? NSColor

        XCTAssertEqual(openingDelimiterColor, .clear)
        XCTAssertEqual(titleColor, systemMetadataTextColor)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererDeemphasizesTomlFrontMatterAsMetadata() {
        let source = """
        +++
        title = "Draft"
        +++
        # Body
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let titleLocation = (source as NSString).range(of: "title").location
        let color = rendered.attribute(.foregroundColor, at: titleLocation, effectiveRange: nil) as? NSColor
        let font = try! XCTUnwrap(rendered.attribute(.font, at: titleLocation, effectiveRange: nil) as? NSFont)

        XCTAssertEqual(rendered.string, source)
        XCTAssertEqual(color, systemMetadataTextColor)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererDeemphasizesHTMLCommentAsMetadata() {
        let source = "Before\n<!-- hidden note -->\nAfter"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let commentLocation = (source as NSString).range(of: "hidden").location
        let color = rendered.attribute(.foregroundColor, at: commentLocation, effectiveRange: nil) as? NSColor
        let font = try! XCTUnwrap(rendered.attribute(.font, at: commentLocation, effectiveRange: nil) as? NSFont)

        XCTAssertEqual(rendered.string, source)
        XCTAssertEqual(color, systemMetadataTextColor)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererDrawsFrontMatterMetadataCard() {
        let source = "---\ntitle: Demo\nauthor: Me\n---\n\nBody paragraph."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let titleLoc = (source as NSString).range(of: "title").location
        let bodyLoc = (source as NSString).range(of: "Body").location

        let panel = rendered.attribute(
            .hiMarkdownCodeBlock,
            at: titleLoc,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground
        XCTAssertNotNil(panel, "front matter should carry a metadata card panel background")
        XCTAssertNil(panel?.language, "the metadata card draws no language label")
        XCTAssertNil(
            rendered.attribute(.hiMarkdownCodeBlock, at: bodyLoc, effectiveRange: nil),
            "body text outside the front matter has no card"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererShowsHTMLCommentDelimitersAsMetadata() {
        // The whole comment is shown as de-emphasized metadata (the `<!--`/`-->`
        // delimiters included), so it reads unmistakably as a comment and stays
        // editable, rather than concealing the delimiters and leaving the body
        // looking like ordinary dimmed prose.
        let source = "Before\n<!-- hidden note -->\nAfter"
        let afterLocation = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: afterLocation, length: 0)]
        )
        let openingColor = rendered.attribute(
            .foregroundColor,
            at: (source as NSString).range(of: "<!--").location,
            effectiveRange: nil
        ) as? NSColor
        let commentColor = rendered.attribute(
            .foregroundColor,
            at: (source as NSString).range(of: "hidden").location,
            effectiveRange: nil
        ) as? NSColor

        XCTAssertEqual(openingColor, systemMetadataTextColor)
        XCTAssertEqual(commentColor, systemMetadataTextColor)
        XCTAssertEqual(rendered.string, source)
    }
}

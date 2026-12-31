import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLinkAndImageRenderingTests: XCTestCase {
    private func makePNGImage(size: NSSize) throws -> Data {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.controlAccentColor.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()

        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    func testFootnoteReferenceInsideQuoteShowsItsNumberAndTooltip() {
        // A footnote reference is an inline construct (applyInlineStyles), so
        // it must style correctly regardless of the enclosing block — a
        // blockquote's own paragraph-level styling must not suppress it.
        let source = """
        > See the note.[^1]

        [^1]: The note body.
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let refRange = (source as NSString).range(
            of: "[^1]",
            options: [],
            range: NSRange(location: 0, length: (source as NSString).range(of: "\n").location)
        )
        let attrs = rendered.attributes(at: refRange.location, effectiveRange: nil)
        XCTAssertEqual(rendered.footnoteNumber(at: refRange.location), "1")
        XCTAssertEqual(attrs[.toolTip] as? String, "The note body.")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testHTMLImageBlockRendersAsImageWhenConcealed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("pic.png")
        try makePNGImage(size: NSSize(width: 320, height: 160)).write(to: imageURL)

        let source = #"<img src="pic.png" width="200">"#
        // No active range → the block is concealed → it should render as an image.
        let rendered = MarkdownAttributeRenderer().render(source, width: 600, activeRanges: [], imageBaseURL: directory)
        let preview = try XCTUnwrap(
            rendered.attribute(.hiMarkdownImagePreview, at: 0, effectiveRange: nil) as? MarkdownImagePreview,
            "a lone <img> block should render as an image preview"
        )
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
        XCTAssertEqual(preview.bounds.width, 200, accuracy: 0.5, "honors the width attribute")
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 2.0, accuracy: 0.01)
    }

    func testHTMLImageBlockStaysRawWhenCaretInside() {
        let source = #"<img src="missing.png">"#
        // Caret inside the block → revealed → no image preview, raw tag editable.
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 600,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        XCTAssertNil(rendered.attribute(.hiMarkdownImagePreview, at: 0, effectiveRange: nil))
    }

    func testRendererStylesLinkNestedInsideEmphasis() {
        // A link inside strong (`**[link](u)**`) keeps its link color and
        // underline (re-applied after dedup dropped the contained link span)
        // while also inheriting the outer bold.
        let source = "**[link](u) end**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let range = (source as NSString).range(of: "link")
        let font = rendered.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
        let color = rendered.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor
        let underline = rendered.attribute(.underlineStyle, at: range.location, effectiveRange: nil) != nil
        XCTAssertEqual(color, NSColor.linkColor, "link text should be link-colored")
        XCTAssertTrue(underline, "link text should be underlined")
        XCTAssertGreaterThanOrEqual(
            NSFontManager.shared.weight(of: font ?? NSFont.systemFont(ofSize: 12)),
            7,
            "link text should be bold"
        )
    }

    func testCellDraftRevealsAHiddenWikiTargetOnlyWhenEditingIt() {
        let text = "Look up\n[[旅行|计划]]" as NSString
        let draft = MarkdownTableDraftSyntax(source: text as String, parser: MarkdownParser())
        XCTAssertTrue(draft.revealedSpans(at: text.range(of: "计划")).isEmpty)
        let revealed = draft.revealedSpans(at: text.range(of: "旅行"))
        XCTAssertEqual(revealed.map { draft.spans[$0].contentRange }, [text.range(of: "计划")])
    }

    func testRendererConcealsNestedAliasedWikilinkPrefix() {
        // A wikilink nested in a larger span is styled only by the nested-recovery
        // pass, which must still conceal the `target|` prefix so the alias-only
        // display matches a standalone aliased wikilink (and the HTML export).
        let source = "**[[Page|Label]]**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let prefix = ns.range(of: "Page|")
        XCTAssertNotEqual(prefix.location, NSNotFound)
        let prefixColor = rendered.attribute(.foregroundColor, at: prefix.location, effectiveRange: nil) as? NSColor
        XCTAssertEqual(prefixColor, .clear, "the `target|` prefix of a nested aliased wikilink must be concealed")
        // The alias stays visible.
        let aliasColor = rendered.attribute(
            .foregroundColor,
            at: ns.range(of: "Label").location,
            effectiveRange: nil
        ) as? NSColor
        XCTAssertNotEqual(aliasColor, .clear, "the alias must remain visible")
    }

    func testRendererShowsALabelForAMissingImageWithinALine() {
        let source = "Look ![Alt text](images/pic.png) here."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let imageLocation = (source as NSString).range(of: "Alt text").location
        let preview = rendered.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview

        XCTAssertNil(preview)
        XCTAssertEqual(rendered.missingPicture(in: (source as NSString).range(of: "![Alt"))?.title, "Alt text")
    }

    func testRendererLoadsLocalImageSpanAsSourcePreservingPreview() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 320, height: 160)).write(to: imageURL)

        let source = "Look ![Diagram](diagram.png) here."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 300,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )
        let imageLocation = (source as NSString).range(of: "Diagram").location
        let preview = try XCTUnwrap(rendered.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)

        XCTAssertEqual(rendered.string, source)
        XCTAssertNil(rendered.attribute(.attachment, at: imageLocation, effectiveRange: nil))
        XCTAssertEqual(preview.bounds.width, 300, accuracy: 0.5, "a wide picture fills the column")
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 2.0, accuracy: 0.01)
    }

    func testInlineImageCarrierReservesImageWidthSoFollowingTextClears() throws {
        // An inline image's carrier glyph must reserve the image's WIDTH (via
        // kern), so text following the image is laid out after it rather than
        // under (and occluded by) the wider drawn image.
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let imageURL = directory.appendingPathComponent("wide.png")
        try makePNGImage(size: NSSize(width: 240, height: 60)).write(to: imageURL)

        let source = "Before ![alt](wide.png) after."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 600,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )
        let ns = source as NSString
        let carrierLocation = ns.range(of: "alt").location
        let preview = try XCTUnwrap(rendered.attribute(
            .hiMarkdownImagePreview,
            at: carrierLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)
        let font = try XCTUnwrap(rendered.attribute(.font, at: carrierLocation, effectiveRange: nil) as? NSFont)
        let kern = (rendered.attribute(.kern, at: carrierLocation, effectiveRange: nil) as? CGFloat) ?? 0
        let carrierChar = ns.substring(with: NSRange(location: carrierLocation, length: 1))
        let naturalWidth = (carrierChar as NSString).size(withAttributes: [.font: font]).width

        XCTAssertGreaterThanOrEqual(
            naturalWidth + kern, preview.bounds.width - 1,
            "the carrier's reserved advance must cover the image width so following text clears it"
        )
    }

    func testRendererLoadsPercentEncodedLocalImageSpanAsSourcePreservingPreview() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram one (final).png")
        try makePNGImage(size: NSSize(width: 320, height: 160)).write(to: imageURL)

        let source = "Look ![Diagram](diagram%20one%20%28final%29.png) here."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 300,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )
        let imageLocation = (source as NSString).range(of: "Diagram").location
        let preview = rendered.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview

        XCTAssertNotNil(preview)
    }

    func testRendererLoadsReferenceStyleLocalImageSpanAsSourcePreservingPreview() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 320, height: 160)).write(to: imageURL)

        let source = """
        Look ![Diagram][diagram] here.

        [diagram]: diagram.png
        """
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 300,
            activeRanges: [NSRange(location: 0, length: 0)],
            imageBaseURL: directory
        )
        let imageLocation = (source as NSString).range(of: "Diagram").location
        let preview = try XCTUnwrap(rendered.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview)

        XCTAssertEqual(rendered.string, source)
        XCTAssertNil(rendered.attribute(.attachment, at: imageLocation, effectiveRange: nil))
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 2.0, accuracy: 0.01)
    }

    func testRendererDoesNotPreviewImageSpanWhileUserIsEditingIt() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makePNGImage(size: NSSize(width: 120, height: 80)).write(to: imageURL)

        let source = "Look ![Diagram](diagram.png) here."
        let imageLocation = (source as NSString).range(of: "Diagram").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 500,
            activeRanges: [NSRange(location: imageLocation, length: 0)],
            imageBaseURL: directory
        )
        let preview = rendered.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview

        XCTAssertNil(preview)
    }

    func testRendererStylesAutolinkAsLinkAndConcealsInactiveAngleBrackets() {
        let source = "Visit <https://example.com> today."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let linkLocation = (source as NSString).range(of: "https://example.com").location
        let openingColor = rendered.attribute(
            .foregroundColor,
            at: (source as NSString).range(of: "<").location,
            effectiveRange: nil
        ) as? NSColor
        let linkColor = rendered.attribute(.foregroundColor, at: linkLocation, effectiveRange: nil) as? NSColor
        let underline = rendered.attribute(.underlineStyle, at: linkLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(openingColor, .clear)
        XCTAssertEqual(linkColor, .linkColor)
        XCTAssertEqual(underline, NSUnderlineStyle.single.rawValue)
    }

    func testRendererStylesBareURLAsLinkWithoutChangingSourceText() {
        let source = "Visit https://example.com/docs."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let linkLocation = (source as NSString).range(of: "https://example.com").location
        let linkColor = rendered.attribute(.foregroundColor, at: linkLocation, effectiveRange: nil) as? NSColor
        let underline = rendered.attribute(.underlineStyle, at: linkLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(rendered.string, source)
        XCTAssertEqual(linkColor, .linkColor)
        XCTAssertEqual(underline, NSUnderlineStyle.single.rawValue)
    }

    func testRendererUsesLinkDestinationAsTooltipWhenTitleIsMissing() {
        let source = "Read [docs](https://example.com/docs) now."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let linkLocation = (source as NSString).range(of: "docs").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: linkLocation, effectiveRange: nil) as? String,
            "https://example.com/docs"
        )
    }

    func testRendererKeepsExplicitLinkTitleAsTooltip() {
        let source = #"Read [docs](https://example.com/docs "Documentation") now."#
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let linkLocation = (source as NSString).range(of: "docs").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: linkLocation, effectiveRange: nil) as? String,
            "Documentation"
        )
    }

    func testRendererUsesNestedLinkDestinationAsTooltipWhenTitleIsMissing() {
        let source = "**Read [docs](https://example.com/docs) now.**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let linkLocation = (source as NSString).range(of: "docs").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: linkLocation, effectiveRange: nil) as? String,
            "https://example.com/docs"
        )
    }

    func testRendererUsesImageDestinationAsTooltipWhenTitleIsMissing() {
        let source = "See ![Diagram](images/flow.png) here."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let imageLocation = (source as NSString).range(of: "Diagram").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: imageLocation, effectiveRange: nil) as? String,
            "images/flow.png"
        )
    }

    func testRendererKeepsExplicitImageTitleAsTooltip() {
        let source = #"See ![Diagram](images/flow.png "System flow") here."#
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let imageLocation = (source as NSString).range(of: "Diagram").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: imageLocation, effectiveRange: nil) as? String,
            "System flow"
        )
    }

    func testRendererThemesWikilinksAndHashtagsWithoutSystemAccentColors() {
        let source = "See [[Page|Label]] and #project/active."
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)
        let labelLocation = (source as NSString).range(of: "Label").location
        let tagLocation = (source as NSString).range(of: "project/active").location
        let linkColor = rendered.attribute(.foregroundColor, at: labelLocation, effectiveRange: nil) as? NSColor
        let tagColor = rendered.attribute(.foregroundColor, at: tagLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(linkColor, palette.color(.link))
        XCTAssertEqual(tagColor, palette.color(.accent))
    }

    func testRendererUsesWikilinkTargetAsTooltip() {
        let source = "See [[notes/2024|Planning Notes]]."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let labelLocation = (source as NSString).range(of: "Planning Notes").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: labelLocation, effectiveRange: nil) as? String,
            "notes/2024"
        )
    }

    func testRendererUsesHashtagNameAsTooltip() {
        let source = "Track #project/active today."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let tagLocation = (source as NSString).range(of: "project/active").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: tagLocation, effectiveRange: nil) as? String,
            "#project/active"
        )
    }

    func testRendererResolvesFootnoteReferenceTooltipThroughLazyIndex() {
        let source = "Body text[^note] continues.\n\n[^note]: A clarifying remark."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let referenceLocation = (source as NSString).range(of: "[^note]").location

        XCTAssertEqual(
            rendered.attribute(.toolTip, at: referenceLocation, effectiveRange: nil) as? String,
            "A clarifying remark."
        )
    }

    func testRendererThemesNestedWikilinksAndHashtagsWithoutSystemAccentColors() {
        let source = "**See [[Page|Label]] and #project/active.**"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)
        let labelLocation = (source as NSString).range(of: "Label").location
        let tagLocation = (source as NSString).range(of: "project/active").location
        let linkColor = rendered.attribute(.foregroundColor, at: labelLocation, effectiveRange: nil) as? NSColor
        let tagColor = rendered.attribute(.foregroundColor, at: tagLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(linkColor, palette.color(.link))
        XCTAssertEqual(tagColor, palette.color(.accent))
    }

    func testRendererDoesNotStyleEscapedAutolinkAsLink() {
        let source = #"Visit \<https://example.com> today."#
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let linkLocation = (source as NSString).range(of: "https://example.com").location
        let linkColor = rendered.attribute(.foregroundColor, at: linkLocation, effectiveRange: nil) as? NSColor
        let underline = rendered.attribute(.underlineStyle, at: linkLocation, effectiveRange: nil) as? Int

        XCTAssertNotEqual(linkColor, .linkColor)
        XCTAssertNil(underline)
    }
}

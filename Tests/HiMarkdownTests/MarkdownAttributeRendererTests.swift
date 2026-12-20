import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownAttributeRendererTests: XCTestCase {
    private let systemMetadataTextColor = ThemePalette(theme: .system).color(.secondaryText).withAlphaComponent(0.82)
    private let systemSubtleMarkupColor = ThemePalette(theme: .system).color(.secondaryText).withAlphaComponent(0.72)

    func testNestedListInsideCalloutStepsIndentPerLevel() {
        // A nested list item inside an alert callout must sit visually deeper
        // than its parent, matching a plain (non-quoted) nested list — see
        // MarkdownNestedListRenderingTests.testUnorderedNestingIncreasesHeadIndent
        // for that already-correct baseline. Depth resets correctly for a
        // sibling after a deeper child (not a running/accumulating offset).
        let source = """
        > [!TIP]
        > - top item
        >   - nested item
        > - second top item

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func headIndent(of text: String) -> CGFloat? {
            let loc = (source as NSString).range(of: text).location
            return (rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle)?.headIndent
        }
        let topIndent = try? XCTUnwrap(headIndent(of: "top item"))
        let nestedIndent = try? XCTUnwrap(headIndent(of: "nested item"))
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!, "a nested item must sit deeper than its parent")
        XCTAssertEqual(
            headIndent(of: "second top item"),
            topIndent,
            "a sibling after a nested child resets to the top-level indent"
        )
    }

    func testNestedTaskListInsideCalloutStepsIndentPerLevel() {
        let source = """
        > [!TIP]
        > - [ ] top task
        >   - [x] nested task

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func headIndent(of text: String) -> CGFloat? {
            let loc = (source as NSString).range(of: text).location
            return (rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle)?.headIndent
        }
        let topIndent = try? XCTUnwrap(headIndent(of: "top task"))
        let nestedIndent = try? XCTUnwrap(headIndent(of: "nested task"))
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!, "a nested task must sit deeper than its parent")
    }

    func testNestedListBulletGlyphShapeVariesByDepthInsideACallout() {
        // The bullet glyph's SHAPE (disc/ring/square) also cycles by nesting
        // depth at the top level; inside a callout it was previously always
        // depth 0 regardless of actual nesting, because the synthetic quoted
        // list block's markupRange started at the marker itself rather than
        // at the item's own leading whitespace.
        let source = """
        > [!TIP]
        > - top item
        >   - nested item

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        var depthsByLocation: [Int: Int] = [:]
        rendered.enumerateAttribute(.hiMarkdownBulletGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, range, _ in
            if let glyph = value as? MarkdownBulletGlyph { depthsByLocation[range.location] = glyph.depth }
        }
        let topBulletLocation = (source as NSString).range(of: "- top item").location
        let nestedBulletLocation = (source as NSString).range(of: "- nested item").location
        XCTAssertEqual(depthsByLocation[topBulletLocation], 0)
        XCTAssertEqual(depthsByLocation[nestedBulletLocation], 1)
    }

    func testFootnoteReferenceInsideQuoteRendersSuperscriptWithTooltip() {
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
        XCTAssertNotNil(attrs[.baselineOffset], "footnote reference renders as superscript even inside a quote")
        XCTAssertEqual(attrs[.toolTip] as? String, "The note body.")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testQuotedOrderedListItemRendersTabularMarkerAndStepsIndentIn() {
        // Ordered lists inside a quote/callout previously had no styling
        // support at all (unlike heading/task/unordered/fenced-code/table),
        // so the marker showed as unstyled plain text. Mirrors the
        // unordered/task quoted-list tests: right-aligned tabular marker,
        // kerned trailing space, and depth-aware indent that resets for a
        // sibling after a nested child.
        let source = """
        > 1. top item
        >    1. nested item
        > 2. second top item

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func headIndent(of text: String) -> CGFloat? {
            let loc = (source as NSString).range(of: text).location
            return (rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle)?.headIndent
        }
        let topIndent = try? XCTUnwrap(headIndent(of: "top item"))
        let nestedIndent = try? XCTUnwrap(headIndent(of: "nested item"))
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!, "a nested ordered item must sit deeper than its parent")
        XCTAssertEqual(
            headIndent(of: "second top item"),
            topIndent,
            "a sibling after a nested child resets to the top-level indent"
        )

        let markerLoc = (source as NSString).range(of: "1.").location
        let markerFont = rendered.attribute(.font, at: markerLoc, effectiveRange: nil) as? NSFont
        let expectedFont = MarkdownAttributeRenderer().orderedMarkerFont()
        XCTAssertEqual(
            markerFont,
            expectedFont,
            "the marker uses the tabular-figure ordered-marker font, matching a top-level ordered item"
        )
        let trailingSpaceLoc = markerLoc + 2
        XCTAssertNotNil(
            rendered.attribute(.kern, at: trailingSpaceLoc, effectiveRange: nil),
            "the marker's trailing space is kerned, matching the top-level ordered marker"
        )
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testInvalidActiveRangesAreIgnoredDuringRendering() {
        let source = "# Title\n\nBody"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [
                NSRange(location: NSNotFound, length: 0),
                NSRange(location: 0, length: -1),
                NSRange(location: 100, length: 0),
                NSRange(location: 2, length: 0)
            ],
            focusMode: true,
            activeLineHighlight: true
        )

        XCTAssertEqual(rendered.string, source)
        XCTAssertEqual(rendered.length, (source as NSString).length)
    }

    func testTaskListInsideCalloutRendersCheckboxGlyphsAndStrikethrough() {
        // A task list nested in an alert callout (not just a plain
        // blockquote) must still get the checkbox glyph and completed-task
        // strikethrough — the callout's own body styling must not suppress
        // the task-list overlay pass.
        let source = """
        > [!NOTE]
        > - [ ] first task
        > - [x] second task

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        var checkboxGlyphCount = 0
        rendered.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { checkboxGlyphCount += 1 }
        }
        XCTAssertEqual(checkboxGlyphCount, 2, "both tasks in the callout get a checkbox glyph")
        let secondTaskRange = (source as NSString).range(of: "second task")
        var sawStrikethrough = false
        rendered.enumerateAttribute(.strikethroughStyle, in: secondTaskRange) { value, _, _ in
            if value != nil { sawStrikethrough = true }
        }
        XCTAssertTrue(sawStrikethrough, "the completed task's text is struck through")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testHeadingSizesScaleWithBodyFontSoHierarchyHoldsAtLargeZoom() {
        // Heading sizes must scale with the body font size; with fixed sizes a
        // large body size overtook H2–H6. At the max body size 28 every heading
        // must stay strictly larger than the previous level and H2 must exceed
        // body — the regression was H2 (26) < body (28).
        let source = "# H1\n\n## H2\n\n### H3\n\n#### H4\n\n##### H5\n\n###### H6\n\nbody"
        let big = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 28, lineHeightMultiple: 1.18)
        )
        let rendered = big.render(source, width: 800)
        let ns = source as NSString
        func size(of needle: String) -> CGFloat {
            let loc = ns.range(of: needle).location
            let font = rendered.attribute(.font, at: loc, effectiveRange: nil) as? NSFont
            return font?.pointSize ?? 0
        }
        let h1 = size(of: "H1"), h2 = size(of: "H2"), h3 = size(of: "H3")
        let h4 = size(of: "H4"), h5 = size(of: "H5"), h6 = size(of: "H6")
        XCTAssertGreaterThan(h1, h2)
        XCTAssertGreaterThan(h2, h3)
        XCTAssertGreaterThan(h3, h4)
        XCTAssertGreaterThan(h4, h5)
        XCTAssertGreaterThan(h5, h6)
        XCTAssertGreaterThan(h2, 28, "H2 must exceed body size at max zoom")

        // Default body size still yields the established H1 size exactly. Read
        // at the heading content ("H1"), not location 0 — the leading `#` markup
        // is concealed to a near-zero font when no caret is inside the heading.
        let dfltSource = "# H1"
        let dflt = MarkdownAttributeRenderer().render(dfltSource, width: 800)
        let h1Loc = (dfltSource as NSString).range(of: "H1").location
        let defaultH1 = dflt.attribute(.font, at: h1Loc, effectiveRange: nil) as? NSFont
        XCTAssertEqual(defaultH1?.pointSize, 32)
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

    func testHeadingSpacingScalesWithBodySizeButUnchangedAtDefault() {
        let ns = "# H1\n\nbody" as NSString
        func h1Spacing(bodySize: Double) -> CGFloat {
            let r = MarkdownAttributeRenderer(settings: EditorRenderSettings(
                bodyFontSize: bodySize,
                lineHeightMultiple: 1.18
            ))
            let rendered = r.render("# H1\n\nbody", width: 800)
            let loc = ns.range(of: "H1").location
            let style = rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle
            return style?.paragraphSpacing ?? 0
        }
        // Default body size 17 → established H1 spacing (16) unchanged.
        XCTAssertEqual(h1Spacing(bodySize: 17), 16, accuracy: 0.01)
        // Larger body → proportionally larger spacing.
        XCTAssertGreaterThan(h1Spacing(bodySize: 28), 16)
    }

    func testRendererPreservesSourceText() {
        let source = "# Title\n\nThis is **bold** and `code`."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source)
    }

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

    func testRendererMergesNestedEmphasisFontTraits() {
        // Emphasis nested inside strong gets BOTH traits on the inner text,
        // not just the outer strong's bold (the inner span is dropped by
        // containment dedup but re-applied by the trait-merge pass).
        let source = "**bold _italic_ end**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let innerRange = ns.range(of: "italic")
        let font = rendered.attribute(.font, at: innerRange.location, effectiveRange: nil) as? NSFont
        let traits = NSFontManager.shared.traits(of: font ?? NSFont.systemFont(ofSize: 12))
        XCTAssertTrue(traits.contains(.italicFontMask), "inner should be italic")
        XCTAssertGreaterThanOrEqual(
            NSFontManager.shared.weight(of: font ?? NSFont.systemFont(ofSize: 12)),
            7,
            "inner should be bold"
        )
        // Same-marker nesting too.
        let same = "*a **b** c*"
        let r2 = MarkdownAttributeRenderer().render(same, width: 800)
        let bRange = (same as NSString).range(of: "b")
        let bFont = r2.attribute(.font, at: bRange.location, effectiveRange: nil) as? NSFont
        let bTraits = NSFontManager.shared.traits(of: bFont ?? NSFont.systemFont(ofSize: 12))
        XCTAssertTrue(bTraits.contains(.italicFontMask))
    }

    func testRendererUsesConfiguredBodyFontSizeAndLineHeight() {
        let source = "Plain paragraph"
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 20, lineHeightMultiple: 1.34)
        ).render(source, width: 800)
        let font = try! XCTUnwrap(rendered.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let paragraph = try! XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle)

        XCTAssertEqual(font.pointSize, 20)
        XCTAssertEqual(paragraph.lineHeightMultiple, 1.34, accuracy: 0.001)
    }

    func testRendererPreservesSourceTextAcrossSupportedBlocksAndSpans() {
        let source = """
        # Title

        > Quote with **strong** text
        - Item with `code`
        [Link](https://example.com)
        ```swift
        """

        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source)
    }

    func testRendererConcealsInactiveInlineMarkup() {
        let source = "This is **bold** text."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let openingMarkerColor = rendered.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? NSColor

        XCTAssertEqual(openingMarkerColor, .clear)
    }

    func testRendererRevealsActiveInlineMarkup() {
        let source = "This is **bold** text."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 11, length: 0)]
        )
        let openingMarkerColor = rendered.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? NSColor

        XCTAssertNotEqual(openingMarkerColor, .clear)
    }

    func testRendererRevealsHardLineBreakMarkupWhileEditingItsLine() {
        let source = "First line  \nSecond line"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 3, length: 0)]
        )
        let markerLocation = (source as NSString).range(of: "  \n").location
        let markerColor = rendered.attribute(.foregroundColor, at: markerLocation, effectiveRange: nil) as? NSColor

        XCTAssertNotEqual(markerColor, .clear)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererConcealsHardLineBreakMarkupWhenEditingAnotherLine() {
        let source = "First line  \nSecond line"
        let secondLineLocation = (source as NSString).range(of: "Second").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: secondLineLocation, length: 0)]
        )
        let markerLocation = (source as NSString).range(of: "  \n").location
        let markerColor = rendered.attribute(.foregroundColor, at: markerLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, .clear)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererConcealsInactiveHeadingClosingMarker() {
        let source = "## Title ##\nPlain"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let closingMarkerLocation = (source as NSString).range(
            of: "##",
            options: [],
            range: NSRange(location: 3, length: 8)
        ).location
        let closingMarkerColor = rendered.attribute(
            .foregroundColor,
            at: closingMarkerLocation,
            effectiveRange: nil
        ) as? NSColor

        XCTAssertEqual(closingMarkerColor, .clear)
    }

    func testRendererConcealsInactiveIndentedHeadingMarkup() {
        let source = "  ## Title ##\nPlain"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let openingMarkerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let closingMarkerColor = rendered.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor

        XCTAssertEqual(openingMarkerColor, .clear)
        XCTAssertEqual(closingMarkerColor, .clear)
    }

    func testRendererStylesSetextHeadingAndConcealsInactiveUnderline() {
        let source = "Title\n====\nPlain"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let titleFont = try! XCTUnwrap(rendered.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let underlineColor = rendered.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor

        XCTAssertEqual(titleFont.pointSize, 32)
        XCTAssertEqual(underlineColor, .clear)
    }

    func testRendererKeepsInactiveOrderedListMarkerSubtlyVisible() {
        let source = "12. Ordered item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, systemSubtleMarkupColor)
    }

    func testRendererThemesInactiveOrderedListMarkerAsSubtleSourceMarkup() {
        let source = "12. Ordered item\nPlain paragraph"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, palette.color(.secondaryText).withAlphaComponent(0.72))
    }

    func testRendererReplacesInactiveUnorderedListMarkerWithBullet() {
        // Inactive `-` markers carry a .hiMarkdownBulletGlyph overlay that the
        // text view draws as a depth-styled bullet, so the marker's own
        // foreground color goes clear.
        let source = "- List item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let attachment = rendered.attribute(.hiMarkdownBulletGlyph, at: 0, effectiveRange: nil) as? MarkdownBulletGlyph

        XCTAssertEqual(markerColor, .clear)
        XCTAssertNotNil(attachment)
    }

    func testRendererLeavesBareUnorderedMarkerLiteralUntilSpaceCommits() {
        // A bare `-` (no following space) is not yet a committed list item, so it
        // renders as plain literal text — no bullet glyph, marker visible — until
        // the committing space is typed. The ordered `1.` marker stays subtly
        // visible (caret-scoped) when inactive.
        let source = "-\n1.\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let bulletColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let bulletAttachment = rendered.attribute(
            .hiMarkdownBulletGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBulletGlyph
        let orderedMarkerColor = rendered.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor

        XCTAssertNotEqual(bulletColor, .clear, "A bare `-` should stay visible literal text, not be concealed")
        XCTAssertNil(bulletAttachment, "A bare `-` should not draw a bullet until the committing space is typed")
        XCTAssertEqual(orderedMarkerColor, systemSubtleMarkupColor)
    }

    func testRendererCommitsBulletWhenEmptyMarkerHasTrailingSpace() {
        // `- ` (marker + space, empty content) is committed by the space, so the
        // bullet renders and the marker is concealed even on an inactive line.
        let source = "- \nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let bulletAttachment = rendered.attribute(
            .hiMarkdownBulletGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBulletGlyph

        XCTAssertEqual(markerColor, .clear, "A committed `- ` marker is concealed under the bullet")
        XCTAssertNotNil(bulletAttachment, "A `- ` with a trailing space commits the bullet")
    }

    func testRendererShowsCheckboxGlyphForInactiveTask() {
        // An inactive (caret elsewhere) task draws the bullet and a real checkbox
        // as attachment glyphs, concealing the literal source.
        let source = "- [ ] Task item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )

        XCTAssertEqual(rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .clear)
        XCTAssertTrue(rendered.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) is MarkdownCheckboxGlyph)
    }

    func testRendererCollapsesInactiveBlockquoteMarker() {
        // The `>` markup is fully concealed (foreground clear, font 0.1pt) for
        // inactive blockquotes; the continuous left bar is painted by
        // `drawBlockListBlockquoteBars` from the cached block list.
        let source = "  > Quote\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, .clear)
    }

    func testRendererKeepsBlockquoteMarkerConcealedWhenActive() {
        // Frozen render: the quote bar is the visual identity, so the literal
        // `>` stays concealed even when the caret is inside the quote — focusing
        // a blockquote must not flash the raw marker or shift the text.
        let source = "> Quote\nPlain paragraph"
        let quoteLocation = (source as NSString).range(of: "Quote").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: quoteLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, .clear)
    }

    func testUnorderedListMarkerFrozenAndIndentStableWhenActive() {
        // Frozen render: focusing a bullet item must not reveal the raw `-` or
        // shift the text. The marker stays concealed and the paragraph indent is
        // identical whether or not the caret is on the line.
        let source = "- Item one\n- Item two"
        let renderer = MarkdownAttributeRenderer()
        let activeLocation = (source as NSString).range(of: "Item one").location
        let inactive = renderer.render(source, width: 800)
        let active = renderer.render(source, width: 800, activeRanges: [NSRange(location: activeLocation, length: 0)])

        XCTAssertEqual(active.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .clear)
        let inactiveIndent = (inactive.attribute(
            .paragraphStyle,
            at: activeLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent
        let activeIndent = (active.attribute(
            .paragraphStyle,
            at: activeLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent
        XCTAssertEqual(inactiveIndent, activeIndent)
    }

    func testRendererIndentsUnorderedListContentLikeNativeListText() {
        let source = "- List item"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "List").location
        let paragraph = try! XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: contentLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)

        XCTAssertEqual(paragraph.firstLineHeadIndent, 24)
        // Native list typography hangs wrapped lines under the item text, so
        // headIndent sits one bullet-box-width past the first-line indent rather
        // than flat with it.
        XCTAssertEqual(paragraph.headIndent, 24 + 1.25 * 17, accuracy: 0.01)
    }

    func testRendererRightAlignsOrderedListNumbersSoContentLeftAligns() {
        let source = "1. one\n2. two\n10. ten\n11. eleven"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        func paragraph(atWord word: String) -> NSParagraphStyle {
            let location = (source as NSString).range(of: word).location
            return try! XCTUnwrap(rendered.attribute(
                .paragraphStyle,
                at: location,
                effectiveRange: nil
            ) as? NSParagraphStyle)
        }
        let oneDigit = paragraph(atWord: "one")
        let twoDigit = paragraph(atWord: "ten")

        // Every item's content (and wrapped lines) share one left edge,
        // regardless of how many digits the number has.
        XCTAssertEqual(oneDigit.headIndent, twoDigit.headIndent, accuracy: 0.01)
        // The number is right-aligned within the marker column: a narrower
        // 1-digit number is pushed further right than a wider 2-digit number, so
        // both numbers' right edges meet the shared content edge.
        XCTAssertGreaterThan(oneDigit.firstLineHeadIndent, twoDigit.firstLineHeadIndent)
        // The marker occupies a real reserved column ahead of the content.
        XCTAssertGreaterThan(oneDigit.headIndent, oneDigit.firstLineHeadIndent)
    }

    func testUnorderedSitsAtSharedBaseWhileOrderedReservesNumberColumn() {
        let ordered = MarkdownAttributeRenderer().render("10. One", width: 800)
        let unordered = MarkdownAttributeRenderer().render("- One", width: 800)
        let orderedParagraph = try! XCTUnwrap(ordered.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        let unorderedIndent = (unordered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?
            .firstLineHeadIndent

        // The unordered marker sits at the shared list base edge.
        XCTAssertEqual(unorderedIndent, 24)
        // The ordered list reserves a number column to the right of that base for
        // its right-aligned number, so its content (and wrapped lines) hang past
        // the base edge rather than starting on it.
        XCTAssertGreaterThan(orderedParagraph.headIndent, 24)
    }

    func testRendererKeepsParenOrderedListMarkerSubtlyVisible() {
        let source = "7) Ordered item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, systemSubtleMarkupColor)
    }

    func testRendererUsesMonospacedFontForFencedCodeContent() {
        let source = """
        ```swift
        let value = "**not strong**"
        ```
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let codeLocation = (source as NSString).range(of: "let value").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: codeLocation, effectiveRange: nil) as? NSFont)

        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererSuppressesSpellCheckingInsideFencedCodeBlock() {
        let source = """
        ```swift
        let value = misspelledIdentifier
        ```
        Outside prose.
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let codeLocation = (source as NSString).range(of: "misspelledIdentifier").location
        let proseLocation = (source as NSString).range(of: "Outside").location

        XCTAssertEqual(rendered.attribute(.spellingState, at: codeLocation, effectiveRange: nil) as? Int, 0)
        XCTAssertNil(rendered.attribute(.spellingState, at: proseLocation, effectiveRange: nil))
    }

    func testRendererConcealsInactiveFencedCodeDelimiters() {
        let source = """
        ```swift
        let value = 1
        ```
        Outside
        """
        let outsideLocation = (source as NSString).range(of: "Outside").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: outsideLocation, length: 0)]
        )
        let openingFenceColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(openingFenceColor, .clear)
    }

    func testRendererKeepsFencedCodeDelimiterConcealedWhenCaretOnFenceLine() {
        // The ``` fence is frozen markup: its language is edited through the
        // panel's bottom-right picker, so a caret on the fence line must not
        // reveal the literal fence (which would also expand the collapsed line
        // and jolt the code panel). It stays concealed regardless of the caret.
        let source = """
        ```swift
        let value = 1
        ```
        """
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800, activeRanges: [NSRange(location: 1, length: 0)])
        let openingFenceColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(openingFenceColor, .clear)
    }

    func testRendererUsesMonospacedFontForIndentedFencedCodeContent() {
        let source = """
          ```swift
        let value = "**not strong**"
          ```
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let codeLocation = (source as NSString).range(of: "let value").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: codeLocation, effectiveRange: nil) as? NSFont)

        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererUsesMonospacedFontForTildeFencedCodeContent() {
        let source = """
        ~~~swift
        let value = "**not strong**"
        ~~~
        """
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let codeLocation = (source as NSString).range(of: "let value").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: codeLocation, effectiveRange: nil) as? NSFont)

        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererDoesNotStyleFourSpaceIndentedThematicBreakAsRule() {
        let source = "Before\n    ---\nAfter"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let dashLocation = (source as NSString).range(of: "---").location
        let color = rendered.attribute(.foregroundColor, at: dashLocation, effectiveRange: nil) as? NSColor

        XCTAssertNotEqual(color, .separatorColor)
    }

    func testRendererKeepsThematicBreakConcealedWhenCaretOnIt() {
        // The thematic break is a frozen rule (painted from the block list), so
        // the literal `---` does not reveal on caret — preventing a click from
        // popping the collapsed line to full height and jolting the page.
        let source = "---"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800, activeRanges: [NSRange(location: 1, length: 0)])
        let color = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, .clear)
    }

    func testRendererUsesMonospacedFontForIndentedCodeBlock() {
        let source = "Before\n\n    let value = \"**not strong**\"\n\nAfter"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let codeLocation = (source as NSString).range(of: "let value").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: codeLocation, effectiveRange: nil) as? NSFont)

        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    func testRendererStylesMissingImageSpanAsSafePlaceholder() {
        let source = "Look ![Alt text](images/pic.png) here."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let imageLocation = (source as NSString).range(of: "Alt text").location
        let color = rendered.attribute(.foregroundColor, at: imageLocation, effectiveRange: nil) as? NSColor
        let preview = rendered.attribute(
            .hiMarkdownImagePreview,
            at: imageLocation,
            effectiveRange: nil
        ) as? MarkdownImagePreview

        XCTAssertEqual(color, .controlAccentColor)
        XCTAssertNil(preview)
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
        XCTAssertLessThanOrEqual(preview.bounds.width, 220)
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

    func testRendererConcealsInactiveTrailingSpacesForHardLineBreak() {
        let source = "First line  \nSecond line"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: (source as NSString).length, length: 0)]
        )
        let firstTrailingSpaceColor = rendered.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor

        XCTAssertEqual(firstTrailingSpaceColor, .clear)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererRevealsActiveHardLineBreakMarkup() {
        let source = "First line\\\nSecond line"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 10, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, .secondaryLabelColor)
        XCTAssertEqual(rendered.string, source)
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

    func testRendererConcealsInactiveEscapeBackslash() {
        let source = #"Use \*literal\* emphasis markers."#
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: (source as NSString).length, length: 0)]
        )
        let firstBackslashColor = rendered.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor
        let escapedAsteriskColor = rendered.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? NSColor

        XCTAssertEqual(firstBackslashColor, .clear)
        XCTAssertEqual(escapedAsteriskColor, .labelColor)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererRevealsActiveEscapeBackslash() {
        let source = #"Use \*literal\* emphasis markers."#
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 5, length: 0)]
        )
        let firstBackslashColor = rendered.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor

        XCTAssertEqual(firstBackslashColor, .secondaryLabelColor)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererRevealsEscapeBackslashWhileEditingItsLine() {
        let source = #"Use \*literal\* emphasis markers."#
        let literalLocation = (source as NSString).range(of: "literal").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: literalLocation, length: 0)]
        )
        let firstBackslashColor = rendered.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor

        XCTAssertEqual(firstBackslashColor, .secondaryLabelColor)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererConcealsEscapeBackslashWhenEditingAnotherLine() {
        let source = #"Use \*literal\* emphasis markers."# + "\nPlain"
        let plainLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: plainLocation, length: 0)]
        )
        let firstBackslashColor = rendered.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor

        XCTAssertEqual(firstBackslashColor, .clear)
        XCTAssertEqual(rendered.string, source)
    }

    func testRendererStylesEmphasisAsItalic() {
        let source = "This is *italic* text."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let italicLocation = (source as NSString).range(of: "italic").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: italicLocation, effectiveRange: nil) as? NSFont)

        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.italic))
    }

    func testRendererDoesNotStyleEscapedEmphasisAsItalic() {
        let source = #"This is \*literal\* text."#
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let literalLocation = (source as NSString).range(of: "literal").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: literalLocation, effectiveRange: nil) as? NSFont)

        XCTAssertFalse(font.fontDescriptor.symbolicTraits.contains(.italic))
    }

    func testRendererDoesNotStyleUnderscoresInsideWordsAsEmphasis() {
        let source = "Keep snake_case_value literal."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let caseLocation = (source as NSString).range(of: "case").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: caseLocation, effectiveRange: nil) as? NSFont)

        XCTAssertFalse(font.fontDescriptor.symbolicTraits.contains(.italic))
    }

    func testRendererConcealsInactiveCodeSpanPadding() {
        let source = "Use ` code ` here."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: (source as NSString).length, length: 0)]
        )
        let leadingPaddingColor = rendered.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? NSColor
        let codeLocation = (source as NSString).range(of: "code").location
        let codeColor = rendered.attribute(.foregroundColor, at: codeLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(leadingPaddingColor, .clear)
        XCTAssertEqual(codeColor, ThemePalette(theme: .system).color(.codeText))
    }

    func testRendererUsesThemeCodeTextForKeyboardAndSampleInlineHTML() {
        let source = "Press <kbd>Cmd</kbd> then read <samp>OK</samp>."
        let palette = ThemePalette(theme: .midnight)
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        ).render(source, width: 800)

        let keyLocation = (source as NSString).range(of: "Cmd").location
        let sampleLocation = (source as NSString).range(of: "OK").location

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: keyLocation, effectiveRange: nil) as? NSColor,
            palette.color(.codeText)
        )
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: sampleLocation, effectiveRange: nil) as? NSColor,
            palette.color(.codeText)
        )
    }

    func testRendererStylesStrongEmphasisAsBoldItalic() {
        let source = "This is ***both*** text."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "both").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: contentLocation, effectiveRange: nil) as? NSFont)
        let traits = font.fontDescriptor.symbolicTraits

        XCTAssertTrue(traits.contains(.italic))
        XCTAssertTrue(traits.contains(.bold))
    }

    func testRendererConcealsInactiveTaskListMarkup() {
        let source = "- [ ] Todo\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, .clear)
    }

    func testActiveTaskKeepsCheckboxGlyphFrozen() {
        // Frozen-render: the checkbox glyph stays visible even when the caret
        // is on the task line. The `[ ]` source remains in storage (source
        // fidelity) but is concealed and replaced by the attachment glyph;
        // toggling between checked / unchecked still works because the
        // attachment is rebuilt every render from `isCompleted`.
        let source = "- [ ]"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 2, length: 0)]
        )

        XCTAssertTrue(rendered.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) is MarkdownCheckboxGlyph)
    }

    func testInactiveEmptyTaskShowsUncheckedGlyph() {
        let source = "- [ ]\nPlain"
        let plain = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: plain, length: 0)]
        )
        XCTAssertTrue(rendered.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) is MarkdownCheckboxGlyph)
    }

    func testTaskCheckboxGlyphUsesThemePaletteColors() throws {
        let source = "- [ ] Todo\n- [x] Done\nPlain"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let plain = (source as NSString).range(of: "Plain").location
        let rendered = renderer.render(source, width: 800, activeRanges: [NSRange(location: plain, length: 0)])
        let unchecked = try XCTUnwrap(rendered.attribute(
            .hiMarkdownCheckboxGlyph,
            at: 2,
            effectiveRange: nil
        ) as? MarkdownCheckboxGlyph)
        let checkedLocation = (source as NSString).range(of: "[x]").location
        let checked = try XCTUnwrap(rendered.attribute(
            .hiMarkdownCheckboxGlyph,
            at: checkedLocation,
            effectiveRange: nil
        ) as? MarkdownCheckboxGlyph)

        XCTAssertEqual(unchecked.color, palette.color(.secondaryText))
        XCTAssertEqual(checked.color, palette.color(.accent))
    }

    func testRendererStylesPlusTaskListItemAsTask() {
        let source = "+ [x] Done"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
    }

    func testRendererThemesCompletedTaskContentAsSecondaryText() {
        let source = "- [x] Done"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let color = rendered.attribute(.foregroundColor, at: contentLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, palette.color(.secondaryText))
    }

    func testRendererStylesIndentedTaskListItemAsTask() {
        let source = "  - [x] Done"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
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

    func testRendererStrikesThroughCompletedTaskContent() {
        let source = "- [x] Done"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
    }

    func testRendererStylesStrikethroughSpan() {
        let source = "Mark ~~deleted~~ text."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "deleted").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
    }

    func testRendererThemesStrikethroughSpanAsSecondaryText() {
        let source = "Mark ~~deleted~~ text."
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "deleted").location
        let color = rendered.attribute(.foregroundColor, at: contentLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, palette.color(.secondaryText))
    }

    func testRendererConcealsInactiveStrikethroughMarkup() {
        let source = "Mark ~~deleted~~ text."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let openingMarkerColor = rendered.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? NSColor

        XCTAssertEqual(openingMarkerColor, .clear)
    }

    func testRendererThemesRevealedEmojiShortcodeAsSecondaryText() {
        let source = "Say :smile: today."
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let shortcodeLocation = (source as NSString).range(of: ":smile:").location
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: shortcodeLocation + 2, length: 0)]
        )
        let color = rendered.attribute(.foregroundColor, at: shortcodeLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, palette.color(.secondaryText))
    }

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

    func testNestedMixedMarkerEmphasisConcealsInnerDelimiters() {
        // `**bold _italic_**`: the inner `_` delimiters were left visible because
        // the nested span is dropped from the primary span list by containment
        // dedup. Concealed, the `_` must be hidden and "italic" bold+italic.
        let source = "top line\nNested **bold _italic_** end."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let ns = source as NSString
        let underscoreLocation = ns.range(of: "_italic_").location
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: underscoreLocation, effectiveRange: nil) as? NSColor,
            .clear
        )

        let italicLocation = ns.range(of: "italic").location
        let font = try! XCTUnwrap(rendered.attribute(.font, at: italicLocation, effectiveRange: nil) as? NSFont)
        let traits = font.fontDescriptor.symbolicTraits
        XCTAssertTrue(traits.contains(.bold))
        XCTAssertTrue(traits.contains(.italic))
    }

    func testInlineCodeSpanContentNotEmphasizedByNestedPass() {
        // Emphasis delimiters inside a code span stay literal. The primary parse
        // drops the emphasis, but the renderer's nested-emphasis trait-merge pass
        // must also respect inline-code precedence — otherwise it italicizes the
        // content and conceals the `*` inside `` `…` `` (regression).
        let source = "Plain `a *b* c` here."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let bFont = rendered.attribute(.font, at: ns.range(of: "b").location, effectiveRange: nil) as? NSFont
        XCTAssertFalse(
            bFont?.fontDescriptor.symbolicTraits.contains(.italic) ?? false,
            "code-span content must not be italicized by the nested pass"
        )
        let starColor = rendered.attribute(
            .foregroundColor,
            at: ns.range(of: "*").location,
            effectiveRange: nil
        ) as? NSColor
        XCTAssertNotEqual(starColor, NSColor.clear, "a `*` inside a code span must stay visible, not be concealed")
    }

    func testCodeSpanFullyInsideStrongKeepsBold() {
        // The complementary case must still work: a code span fully contained in a
        // strong run (`**a `b` c**`) keeps the surrounding bold.
        let source = "Plain **a `b` c** here."
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let aFont = rendered.attribute(.font, at: ns.range(of: "a `b`").location, effectiveRange: nil) as? NSFont
        XCTAssertTrue(
            aFont?.fontDescriptor.symbolicTraits.contains(.bold) ?? false,
            "strong containing a code span must keep bold around it"
        )
    }

    func testActiveNestedEmphasisRevealsInnerDelimiters() {
        let source = "Nested **bold _italic_** end."
        let underscore = (source as NSString).range(of: "_italic_").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: underscore, length: 0)]
        )
        // Caret inside the span: the `_` is shown (not concealed/clear) for editing.
        XCTAssertNotEqual(rendered.attribute(.foregroundColor, at: underscore, effectiveRange: nil) as? NSColor, .clear)
    }

    func testConcealedAlertInstallsIconAndConcealsBrackets() {
        let source = "intro\n\n> [!NOTE]\n> Body.\n\nAfter."
        let after = (source as NSString).range(of: "After").location
        // A concrete-appearance palette (daylight) so the kind accent is a
        // stable color rather than the auto theme's dynamic one.
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: .daylight)
            )
        )
        let rendered = renderer.render(source, width: 700, activeRanges: [NSRange(location: after, length: 0)])
        let ns = source as NSString
        let bracketLocation = ns.range(of: "[!NOTE]").location

        // Icon attachment on the `[`; the `!` and `]` are concealed; "NOTE" accent.
        XCTAssertTrue(rendered.attribute(
            .hiMarkdownInlineImageGlyph,
            at: bracketLocation,
            effectiveRange: nil
        ) is MarkdownInlineImageGlyph)
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: bracketLocation + 1, effectiveRange: nil) as? NSColor,
            .clear
        )
        let noteLocation = ns.range(of: "NOTE").location
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: noteLocation, effectiveRange: nil) as? NSColor,
            MarkdownAttributeRenderer.alertAccent(for: .note, prefersDark: false)
        )
    }

    func testAlertBodyQuoteMarkersStayConcealedWhileEditing() {
        let source = "intro\n\n> [!NOTE]\n> body line\n\nAfter."
        let ns = source as NSString
        let bodyMarker = ns.range(of: "> body").location
        let bodyText = ns.range(of: "body").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: bodyText, length: 0)]
        )
        XCTAssertEqual(rendered.attribute(.foregroundColor, at: bodyMarker, effectiveRange: nil) as? NSColor, .clear)
        XCTAssertEqual(
            rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: bodyMarker, effectiveRange: nil) as? Bool,
            true
        )
    }

    func testRendererThemesAlertBodyAsSecondaryText() {
        let source = "> [!NOTE]\n> Body."
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 700)
        let bodyLocation = (source as NSString).range(of: "Body").location
        let color = rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, palette.color(.secondaryText))
    }

    func testEditingTheAlertMarkerShowsItsLiteralCharacters() {
        let source = "> [!NOTE]\n> Body."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: 3, length: 0)]
        )
        let bracketLocation = (source as NSString).range(of: "[!NOTE]").location
        XCTAssertNil(rendered.attribute(.hiMarkdownInlineImageGlyph, at: bracketLocation, effectiveRange: nil))
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: bracketLocation, effectiveRange: nil) as? NSColor,
            .clear
        )
    }

    func testAlertMarkerKeepsAccentColorNotDimmedMarkup() {
        // The `[!KIND]` line is the callout title and must stay in the kind's
        // accent color; styleBlockMarkup must not overwrite it with the generic
        // dimmed-markup gray.
        let source = "> [!NOTE]\n> Body of the note.\n\nAfter."
        let after = (source as NSString).range(of: "After").location
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: .daylight)
            )
        )
        let rendered = renderer.render(source, width: 700, activeRanges: [NSRange(location: after, length: 0)])
        let noteLocation = (source as NSString).range(of: "NOTE").location
        let color = rendered.attribute(.foregroundColor, at: noteLocation, effectiveRange: nil) as? NSColor
        // The kind accent (not the dimmed-markup gray) — theme-aware, light variant.
        XCTAssertEqual(color, MarkdownAttributeRenderer.alertAccent(for: .note, prefersDark: false))
        XCTAssertNotEqual(color, ThemePalette(theme: .daylight).color(.secondaryText))
    }

    func testActiveMathSourceUsesQuietThemeTextInsteadOfSyntaxPurple() throws {
        let source = """
        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                codeBlockTheme: .dark,
                palette: palette
            )
        )

        let rendered = renderer.render(
            source,
            width: 700,
            activeRanges: [NSRange(location: body.location + 2, length: 0)]
        )
        let color = try XCTUnwrap(rendered.attribute(
            NSAttributedString.Key.foregroundColor,
            at: body.location,
            effectiveRange: nil
        ) as? NSColor)
        let resolved = try XCTUnwrap(color.usingColorSpace(NSColorSpace.sRGB))

        XCTAssertEqual(ThemeColor.hex(from: resolved), ThemeColor.hex(from: palette.color(.mathSource)))
        XCTAssertNotEqual(ThemeColor.hex(from: resolved), "#FF7DBB")
    }
}

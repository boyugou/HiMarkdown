import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownAttributeRendererTests: XCTestCase {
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

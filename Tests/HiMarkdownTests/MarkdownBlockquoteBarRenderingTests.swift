import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownBlockquoteBarRenderingTests: XCTestCase {
    func testConcealedBlockquoteMarkerCollapsesAndIsLocatableFromBlockList() {
        // Plain blockquotes use the continuous left-edge bar drawn by
        // `drawBlockListBlockquoteBars`; the `>` markup is just collapsed
        // here so it stops contributing horizontal width. The bar itself is
        // located via the cached block list.
        let source = "> Quote\nPlain"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )

        let color = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.clear)

        let parsed = MarkdownParser().parse(source)
        XCTAssertTrue(parsed.blocks.contains { $0.kind == .quote })
    }

    func testBareMarkerAfterAQuoteLikeHTMLCommentStartsAsSource() {
        let source = "<!--\n> End of comment -->\n>"
        let caret = NSRange(location: source.utf16.count, length: 0)
        let rendered = MarkdownAttributeRenderer().render(source, width: 640, activeRanges: [caret])
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: caret.location - 1, effectiveRange: nil) as? NSColor,
            .clear
        )
    }

    func testQuoteMarkerAfterALeadingTabIsIndentedCode() {
        let parsed = MarkdownParser().parse("\t> an indented code sample")
        XCTAssertEqual(parsed.blocks.first?.kind, .indentedCodeBlock)
    }

    func testQuotedHeadingRendersAsHeadingInsideTheQuote() {
        let source = "> ### Quoted heading"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let headingLoc = ns.range(of: "Quoted heading").location
        let hashLoc = ns.range(of: "###").location

        let headingFont = rendered.attribute(.font, at: headingLoc, effectiveRange: nil) as? NSFont
        XCTAssertGreaterThan(
            headingFont?.pointSize ?? 0,
            CGFloat(EditorRenderSettings.default.bodyFontSize),
            "a heading written inside a quote should use the larger heading font"
        )
        let markerFont = rendered.attribute(.font, at: hashLoc, effectiveRange: nil) as? NSFont
        XCTAssertLessThan(markerFont?.pointSize ?? 99, 1.0, "the quoted heading's ### marker is concealed")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testQuotedCompletedTaskRendersCheckboxAndStrikethrough() {
        let source = "> - [x] finished item"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let bracketLoc = ns.range(of: "[").location
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownCheckboxGlyph, at: bracketLoc, effectiveRange: nil),
            "a task item inside a quote should draw a checkbox glyph"
        )
        let contentLoc = ns.range(of: "finished").location
        let strike = rendered.attribute(.strikethroughStyle, at: contentLoc, effectiveRange: nil) as? Int
        XCTAssertEqual(strike, NSUnderlineStyle.single.rawValue, "a completed quoted task's text is struck through")
        XCTAssertEqual(rendered.string, source)
    }

    func testQuotedOpenTaskRendersCheckboxWithoutStrikethrough() {
        let source = "> - [ ] open item"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let bracketLoc = ns.range(of: "[").location
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownCheckboxGlyph, at: bracketLoc, effectiveRange: nil),
            "an open task inside a quote should draw a checkbox glyph"
        )
        let contentLoc = ns.range(of: "open item").location
        XCTAssertNil(
            rendered.attribute(.strikethroughStyle, at: contentLoc, effectiveRange: nil),
            "an open quoted task is not struck through"
        )
    }

    func testQuotedUnorderedListItemRendersBulletGlyph() {
        let source = "> - a quoted bullet item"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let dashLoc = (source as NSString).range(of: "-").location
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownBulletGlyph, at: dashLoc, effectiveRange: nil),
            "an unordered list item inside a quote should draw a bullet glyph"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testNestedQuotedUnorderedListItemStepsIndentIn() {
        // A nested item inside a plain (non-callout) blockquote must also sit
        // deeper than its parent, matching the callout case
        // (MarkdownAttributeRendererTests.testNestedListInsideCalloutStepsIndentPerLevel).
        let source = "> - top\n>   - nested\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let topIndent = (rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "top").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent
        let nestedIndent = (rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "nested").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!)
        XCTAssertEqual(rendered.string, source)
    }

    func testQuotedFencedCodeBlockRendersAsCodePanel() {
        let source = "> ```swift\n> let x = 1\n> let y = 2\n> ```\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let codeLoc = ns.range(of: "let x").location
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownCodeBlock, at: codeLoc, effectiveRange: nil),
            "code content inside a quote should carry the code panel background"
        )
        let codeFont = rendered.attribute(.font, at: codeLoc, effectiveRange: nil) as? NSFont
        XCTAssertNotEqual(
            codeFont?.pointSize ?? 0,
            CGFloat(EditorRenderSettings.default.bodyFontSize),
            "quoted code uses the code font, not the body font"
        )

        let fenceLoc = ns.range(of: "```swift").location
        let fenceFont = rendered.attribute(.font, at: fenceLoc, effectiveRange: nil) as? NSFont
        XCTAssertLessThan(fenceFont?.pointSize ?? 99, 1.0, "the quoted code fence delimiter line is concealed")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testQuotedTableRendersAsGridImage() {
        let source = "> | k | v |\n> | --- | --- |\n> | 1 | one |\n> | 2 | two |\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        var hasGrid = false
        rendered.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, stop in
            if value != nil { hasGrid = true; stop.pointee = true }
        }
        XCTAssertTrue(hasGrid, "a table inside a quote should render as a grid image")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testNestedAlertHeaderInsideQuoteIsAccented() {
        let source = "> > [!WARNING]\n> > body of the nested alert\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        // The header renders as a callout "icon KIND": the KIND label is bold and
        // accented (the `[!` `]` brackets conceal; see MarkdownNestedAlertCalloutTests).
        let kindLoc = (source as NSString).range(of: "WARNING").location
        let font = rendered.attribute(.font, at: kindLoc, effectiveRange: nil) as? NSFont
        XCTAssertTrue(
            font?.fontDescriptor.symbolicTraits.contains(.bold) ?? false,
            "a nested alert's KIND label reads as a bold callout header"
        )
        let color = rendered.attribute(.foregroundColor, at: kindLoc, effectiveRange: nil) as? NSColor
        XCTAssertNotEqual(
            color,
            EditorRenderSettings.default.palette.color(.secondaryText),
            "the KIND label is in the alert accent, not the default quote color"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testActiveBlockquoteMarkerStaysConcealed() {
        let source = "> Quote"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 2, length: 0)]
        )
        // Frozen render: the quote bar is the visual identity, so the literal `>`
        // stays concealed (clear) even when the caret is on the line — focusing a
        // quote must not reveal the raw marker or shift the text.
        let color = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.clear)
    }

    func testRendererPreservesSourceTextForBlockquotes() {
        let source = "> Quote\nPlain"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source)
    }

    @MainActor
    func testBlockquoteBarUsesThemeSecondaryText() {
        let container = MarkdownTextViewContainer()
        let palette = ThemePalette(theme: .midnight)
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: palette
        )

        XCTAssertEqual(container.textView.blockquoteBarColor, palette.color(.secondaryText).withAlphaComponent(0.55))
    }

    func testConcealedAlertInstallsIconGlyphAndIsParsedAsAlert() {
        // The accent left bar + tinted background are draw-time overlays keyed
        // on the parsed `.alert` block (see drawBlockListAlertBackgrounds), not
        // attributes — so assert the parsed block plus the concealed `[!NOTE]`
        // icon glyph that the renderer installs.
        let source = "> [!NOTE]\n> body\n\nPlain"
        let ns = source as NSString
        let paragraphLocation = ns.range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )

        let parsed = MarkdownParser().parse(source)
        XCTAssertTrue(parsed.blocks.contains { if case .alert = $0.kind { return true }; return false })

        let bracket = ns.range(of: "[!NOTE]").location
        XCTAssertTrue(rendered.attribute(
            .hiMarkdownInlineImageGlyph,
            at: bracket,
            effectiveRange: nil
        ) is MarkdownInlineImageGlyph)
    }
}

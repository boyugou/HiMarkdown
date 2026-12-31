import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownCodeBlockRenderingTests: XCTestCase {
    func testRenderingOnlyOneFenceStillIdentifiesItsWholeLine() {
        let source = "Top\n~~~swift\nlet value = 1\n~~~\nEnd"
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let text = source as NSString
        for edge in [MarkdownCodeFenceEdge.opening, .closing] {
            let marker = text.range(of: "~~~", options: edge == .opening ? [] : .backwards)
            let line = text.lineRange(for: marker)
            for window in [nil, line] {
                let rendered = renderer.render(document: document, width: 800, restrictedTo: window)
                for index in [line.location, NSMaxRange(line) - 1] {
                    XCTAssertEqual(
                        rendered.attribute(.hiMarkdownCodeFenceEdge, at: index, effectiveRange: nil)
                            as? MarkdownCodeFenceEdge, edge
                    )
                }
                XCTAssertNil(rendered.attribute(.hiMarkdownCodeFenceEdge, at: NSMaxRange(line), effectiveRange: nil))
            }
        }
    }

    func testCodeLanguageLabelLayoutSkipsCrowdedPanels() {
        let panel = NSRect(x: 20, y: 40, width: 92, height: 48)

        XCTAssertNil(
            MarkdownCodeLanguageLabelLayout.frame(for: "verylonglanguage", in: panel, bodyFontSize: 17),
            "language labels should disappear instead of crowding or overlapping code source in narrow panels"
        )
    }

    func testCodeLanguageLabelLayoutKeepsLabelInBottomRightChrome() throws {
        let panel = NSRect(x: 20, y: 40, width: 420, height: 72)
        let frame = try XCTUnwrap(MarkdownCodeLanguageLabelLayout.frame(for: "swift", in: panel, bodyFontSize: 17))

        XCTAssertGreaterThanOrEqual(frame.minX, panel.minX + MarkdownCodeLanguageLabelLayout.minimumLeadingClearance)
        XCTAssertLessThanOrEqual(frame.maxX, panel.maxX - MarkdownCodeLanguageLabelLayout.trailingInset)
        XCTAssertEqual(frame.maxY, panel.maxY - MarkdownCodeLanguageLabelLayout.bottomInset, accuracy: 0.5)
    }

    func testFencedCodeBlockBodyDoesNotReserveTrailingSpaceForChromeLabel() {
        let source = "```swift\nlet value = 1\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let bodyLocation = (source as NSString).range(of: "let value").location
        let paragraph = rendered.attribute(.paragraphStyle, at: bodyLocation, effectiveRange: nil) as? NSParagraphStyle

        XCTAssertEqual(
            paragraph?.tailIndent,
            -MarkdownCodeBlockMetrics.sourceHorizontalInset,
            "the language label is panel chrome and must not shrink every code line's wrapping width"
        )
    }

    func testPlainFencedCodeBlockKeepsStandardTrailingInset() {
        let source = "```\nlet value = 1\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let bodyLocation = (source as NSString).range(of: "let value").location
        let paragraph = rendered.attribute(.paragraphStyle, at: bodyLocation, effectiveRange: nil) as? NSParagraphStyle

        XCTAssertEqual(paragraph?.tailIndent, -MarkdownCodeBlockMetrics.sourceHorizontalInset)
    }

    func testFencedCodeBlockBodyHasPanelAndMonospaceFont() {
        let source = "```swift\nlet x = 1\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let bodyLocation = (source as NSString).range(of: "let x = 1").location
        let panel = rendered.attribute(
            .hiMarkdownCodeBlock,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground
        let font = rendered.attribute(.font, at: bodyLocation, effectiveRange: nil) as? NSFont

        XCTAssertNotNil(panel)
        XCTAssertNotNil(font)
        XCTAssertTrue(font?.fontDescriptor.symbolicTraits.contains(.monoSpace) ?? false)
    }

    func testFencedCodeDelimitersSharePanelWithBody() {
        let source = "```swift\nlet x = 1\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let nsSource = source as NSString

        let bodyLocation = nsSource.range(of: "let x = 1").location
        let openingDelimiterLocation = nsSource.range(of: "```swift").location
        let closingDelimiterLocation = nsSource.range(of: "```", options: .backwards).location

        // All three regions carry the code-block panel attribute, so the view
        // draws one continuous panel behind the whole block.
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: bodyLocation, effectiveRange: nil))
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: openingDelimiterLocation, effectiveRange: nil))
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: closingDelimiterLocation, effectiveRange: nil))
    }

    func testFencedCodeFencesStayConcealedWhenCaretOnFenceLine() {
        // The opening/closing ``` fences are frozen markup: language editing is
        // done through the bottom-right picker, so the literal fence never
        // reveals on caret/click. Revealing it would also expand the collapsed
        // fence line and grow the panel, jolting everything below it.
        let source = "```python\nprint(1)\n```"
        let nsSource = source as NSString
        let openingFence = nsSource.range(of: "```python")
        let closingFence = nsSource.range(of: "```", options: .backwards)

        func fenceFontSize(caretAt caret: Int) -> CGFloat {
            let rendered = MarkdownAttributeRenderer().render(
                source,
                width: 800,
                activeRanges: [NSRange(location: caret, length: 0)]
            )
            let font = rendered.attribute(.font, at: openingFence.location, effectiveRange: nil) as? NSFont
            return font?.pointSize ?? -1
        }

        // Caret on the opening fence line keeps the fence collapsed (~0pt).
        XCTAssertEqual(
            fenceFontSize(caretAt: openingFence.location + 1),
            MarkdownAttributeRenderer.concealedMarkupFontSize,
            accuracy: 0.001,
            "the opening fence must stay concealed when the caret is on its line"
        )

        // The closing fence likewise stays concealed when the caret reaches it.
        let closingRendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: closingFence.location, length: 0)]
        )
        let closingFont = closingRendered.attribute(.font, at: closingFence.location, effectiveRange: nil) as? NSFont
        XCTAssertEqual(
            closingFont?.pointSize ?? -1,
            MarkdownAttributeRenderer.concealedMarkupFontSize,
            accuracy: 0.001,
            "the closing fence must stay concealed when the caret is on its line"
        )
    }

    func testFencedCodeFenceRevealsWhenSimpleBlockMarkupRevealEnabled() {
        // Power users who opt into revealing simple block markup on focus get the
        // fence too, consistent with headings/list markers.
        let source = "```python\nprint(1)\n```"
        let openingFence = (source as NSString).range(of: "```python")
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                revealsSimpleBlockMarkupOnFocus: true
            )
        ).render(source, width: 800, activeRanges: [NSRange(location: openingFence.location + 1, length: 0)])
        let font = rendered.attribute(.font, at: openingFence.location, effectiveRange: nil) as? NSFont
        XCTAssertGreaterThan(
            font?.pointSize ?? 0,
            1,
            "with reveal-simple-block-markup on, the focused fence shows at full size"
        )
    }

    func testIndentedCodeReservesNoLineNumberGutterAndCoversWholeLine() {
        // Indented code shows no line-number gutter: each indented line is its
        // own block, so a per-block counter cannot number a run 1..n across
        // partial renders, and a reserved-but-unnumbered gutter overlapped the
        // code. The code paragraph style must cover the WHOLE line (including the
        // leading 4-space indent), since TextKit reads a line's style from its
        // first glyph — styling only the post-indent content left the line at the
        // default headIndent 0.
        let source = "Intro\n\n    line one\n    line two\n\nEnd"
        let nsSource = source as NSString
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                showsCodeBlockLineNumbers: true
            )
        ).render(source, width: 800)

        let lineOne = nsSource.range(of: "line one")
        let lineStart = nsSource.lineRange(for: NSRange(location: lineOne.location, length: 0)).location

        XCTAssertNil(
            rendered.attribute(.hiMarkdownCodeLineNumbers, at: lineOne.location, effectiveRange: nil),
            "indented code does not emit line numbers"
        )
        let headAtLineStart = (rendered.attribute(
            .paragraphStyle,
            at: lineStart,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent
        let headAtContent = (rendered.attribute(
            .paragraphStyle,
            at: lineOne.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent
        XCTAssertEqual(headAtLineStart, headAtContent, "the code paragraph style must cover the leading indent")
        // The whole line carries the code-block panel, including the leading indent.
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: lineStart, effectiveRange: nil))
    }

    func testFenceSpacingSurvivesPartialRender() {
        // The fence spacing (the gap above/below the panel) must not depend on
        // block-processing order. A full render styles document.blocks (content
        // last); a partial/windowed render — the click path — styles blocks
        // source-ordered, where the fence-delimiter blocks run AFTER the content
        // block and would overwrite the spacing it applied. If that happens, the
        // panel's top/bottom interior padding collapses the moment the caret
        // enters the block. Both fences must keep their spacing in a partial
        // render of just the block.
        let source = "Above\n\n```swift\nlet x = 1\n```\n\nBelow"
        let nsSource = source as NSString
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let openLoc = nsSource.range(of: "```swift").location
        let closeLoc = nsSource.range(of: "```", options: .backwards).location
        let blockRange = NSRange(location: openLoc, length: closeLoc + 3 - openLoc)

        let partial = renderer.render(
            document: document,
            width: 800,
            restrictedTo: blockRange,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        )
        let openSpacingBefore = (partial.attribute(
            .paragraphStyle,
            at: openLoc,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.paragraphSpacingBefore ?? -1
        let closeSpacing = (partial.attribute(.paragraphStyle, at: closeLoc, effectiveRange: nil) as? NSParagraphStyle)?
            .paragraphSpacing ?? -1

        XCTAssertGreaterThan(openSpacingBefore, 1, "the opening fence keeps its spacing-before in a partial render")
        XCTAssertGreaterThan(closeSpacing, 1, "the closing fence keeps its spacing in a partial render")
    }

    func testLineAfterClosingFenceDoesNotCarryCodeBlockPanel() {
        let source = "```swift\nlet x = 1\n```\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let nsSource = source as NSString
        let closingDelimiterLocation = nsSource.range(of: "```", options: .backwards).location
        let trailingNewlineLocation = nsSource.length - 1

        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: closingDelimiterLocation, effectiveRange: nil))
        XCTAssertNil(rendered.attribute(.hiMarkdownCodeBlock, at: trailingNewlineLocation, effectiveRange: nil))
    }

    func testLongerFenceTreatsInnerTripleBacktickAsCodeContent() {
        // A four-backtick opener is closed only by a run of four-or-more
        // backticks, so the inner ``` line is code content (monospace, shares
        // the panel) rather than a fence that splits the block.
        let source = "````\n```python\nprint(\"x\")\n```\n````\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let innerFenceLocation = ns.range(of: "```python").location
        let panel = rendered.attribute(.hiMarkdownCodeBlock, at: innerFenceLocation, effectiveRange: nil)
        let font = rendered.attribute(.font, at: innerFenceLocation, effectiveRange: nil) as? NSFont

        XCTAssertNotNil(panel, "inner ``` line should be inside the outer code panel")
        XCTAssertTrue(font?.fontDescriptor.symbolicTraits.contains(.monoSpace) ?? false)
    }

    func testIndentedCodeBlockHasPanelAndMonospaceFont() {
        let source = "Paragraph\n\n    let x = 1\n    let y = 2\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let bodyLocation = (source as NSString).range(of: "let x = 1").location
        let panel = rendered.attribute(
            .hiMarkdownCodeBlock,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground
        let font = rendered.attribute(.font, at: bodyLocation, effectiveRange: nil) as? NSFont

        XCTAssertNotNil(panel)
        XCTAssertNotNil(font)
        XCTAssertTrue(font?.fontDescriptor.symbolicTraits.contains(.monoSpace) ?? false)
    }

    func testRendererPreservesSourceTextForCodeBlocks() {
        let source = "```swift\nlet x = 1\n```\n\n    indented = true\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source)
    }

    func testCodeGutterGivesWayToTypingAtLargeTextSizesAndComesBackWhenThereIsRoom() throws {
        let source = "```swift\nlet x = 1\n```"
        let body = (source as NSString).range(of: "let").location
        let renderer = MarkdownAttributeRenderer(settings: EditorRenderSettings(
            bodyFontSize: 27, lineHeightMultiple: 1.18, showsCodeBlockLineNumbers: true
        ))
        for width in [CGFloat(351), 120, 351] {
            let rendered = renderer.render(source, width: width)
            let numbers = rendered.attribute(.hiMarkdownCodeLineNumbers, at: body, effectiveRange: nil)
            XCTAssertEqual(numbers != nil, width > 120)
            let paragraph = try XCTUnwrap(rendered.attribute(
                .paragraphStyle,
                at: body,
                effectiveRange: nil
            ) as? NSParagraphStyle)
            let room = width + paragraph.tailIndent - max(paragraph.firstLineHeadIndent, paragraph.headIndent)
            XCTAssertGreaterThanOrEqual(room, 27)
            XCTAssertEqual(rendered.string, source)
        }
    }

    func testCodeLineNumberingAddsPresentationAttributeOnlyToCodeBody() {
        let source = "```swift\nlet x = 1\nlet y = 2\n```"
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                showsCodeBlockLineNumbers: true
            )
        ).render(source, width: 800)
        let nsSource = source as NSString

        let openingDelimiterLocation = nsSource.range(of: "```swift").location
        let bodyLocation = nsSource.range(of: "let x = 1").location
        let closingDelimiterLocation = nsSource.range(of: "```", options: .backwards).location
        let lineNumberStyle = rendered.attribute(
            .hiMarkdownCodeLineNumbers,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownCodeLineNumberStyle
        let paragraph = rendered.attribute(.paragraphStyle, at: bodyLocation, effectiveRange: nil) as? NSParagraphStyle

        XCTAssertEqual(rendered.string, source)
        XCTAssertNil(rendered.attribute(.hiMarkdownCodeLineNumbers, at: openingDelimiterLocation, effectiveRange: nil))
        XCTAssertNil(rendered.attribute(.hiMarkdownCodeLineNumbers, at: closingDelimiterLocation, effectiveRange: nil))
        XCTAssertNotNil(lineNumberStyle)
        XCTAssertGreaterThan(paragraph?.headIndent ?? 0, 50)
    }

    func testCodeLineNumberingStoresPerLineNumbers() {
        let source = "```swift\nlet x = 1\nlet y = 2\n```"
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                showsCodeBlockLineNumbers: true
            )
        ).render(source, width: 800)
        let nsSource = source as NSString
        let firstLine = nsSource.range(of: "let x = 1")
        let secondLine = nsSource.range(of: "let y = 2")

        let firstStyle = rendered.attribute(.hiMarkdownCodeLineNumbers, at: firstLine.location, effectiveRange: nil)
            as? MarkdownCodeLineNumberStyle
        let secondStyle = rendered.attribute(.hiMarkdownCodeLineNumbers, at: secondLine.location, effectiveRange: nil)
            as? MarkdownCodeLineNumberStyle

        XCTAssertEqual(firstStyle?.lineNumber, 1)
        XCTAssertEqual(secondStyle?.lineNumber, 2)
    }

    func testCodeBlockTabWidthSetsProportionalDefaultTabInterval() {
        let source = "```\n\tindented\n```"
        func tabInterval(width: Int) -> CGFloat {
            let rendered = MarkdownAttributeRenderer(
                settings: EditorRenderSettings(
                    bodyFontSize: 17,
                    lineHeightMultiple: 1.18,
                    codeBlockTabWidth: width
                )
            ).render(source, width: 800)
            let bodyLocation = (source as NSString).range(of: "indented").location
            let paragraph = rendered.attribute(
                .paragraphStyle,
                at: bodyLocation,
                effectiveRange: nil
            ) as? NSParagraphStyle
            return paragraph?.defaultTabInterval ?? 0
        }

        let two = tabInterval(width: 2)
        let eight = tabInterval(width: 8)
        XCTAssertGreaterThan(two, 0, "a code block must set a positive tab interval")
        // The tab stop scales with the configured width (4x for 2 -> 8 spaces),
        // and the code-block paragraph clears default tab stops so this governs.
        XCTAssertEqual(eight, two * 4, accuracy: 0.5)
    }

    func testCodeBlockTabWidthIsClampedToSaneRange() {
        // Out-of-range values clamp instead of producing a zero/huge tab stop.
        let settings = EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, codeBlockTabWidth: 99)
        XCTAssertEqual(settings.codeBlockTabWidth, 8)
        let low = EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, codeBlockTabWidth: 0)
        XCTAssertEqual(low.codeBlockTabWidth, 1)
    }

    func testCodeLineNumberAutoColorUsesThemeSecondaryText() {
        let source = "```swift\nlet x = 1\n```"
        let palette = ThemePalette(theme: .midnight)
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                showsCodeBlockLineNumbers: true,
                palette: palette
            )
        ).render(source, width: 800)
        let bodyLocation = (source as NSString).range(of: "let x = 1").location
        let lineNumberStyle = rendered.attribute(
            .hiMarkdownCodeLineNumbers,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownCodeLineNumberStyle

        XCTAssertEqual(lineNumberStyle?.color, palette.color(.secondaryText))
    }

    func testCodeLanguageLabelAutoColorUsesThemeSecondaryText() {
        let source = "```swift\nlet x = 1\n```"
        let palette = ThemePalette(theme: .midnight)
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        ).render(source, width: 800)
        let bodyLocation = (source as NSString).range(of: "let x = 1").location
        let panel = rendered.attribute(
            .hiMarkdownCodeBlock,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground

        XCTAssertEqual(panel?.language, "swift")
        XCTAssertEqual(panel?.labelColor, palette.color(.secondaryText))
    }

    func testCodeLanguageLabelKeepsMathLabelHumanReadable() {
        XCTAssertEqual(MarkdownCodeLanguageLabelLayout.labelText(for: "swift"), "SWIFT")
        XCTAssertEqual(MarkdownCodeLanguageLabelLayout.labelText(for: "Math"), "Math")
    }

    func testAutoCodeBlockPanelUsesCurrentThemePalette() {
        let source = "```swift\nplainIdentifier\n```"
        let theme = EditorTheme(
            name: "Custom Dark",
            prefersDarkAppearance: true,
            colors: [
                ThemeColorToken.codeBackground.rawValue: "#101820",
                ThemeColorToken.codeText.rawValue: "#DDE7F0",
                ThemeColorToken.secondaryText.rawValue: "#9AA7B2",
            ]
        )
        let palette = ThemePalette(theme: theme)
        let rendered = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        ).render(source, width: 800)
        let bodyLocation = (source as NSString).range(of: "plainIdentifier").location
        let panel = rendered.attribute(
            .hiMarkdownCodeBlock,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground

        XCTAssertEqual(panel?.fill, palette.color(.codeBackground))
        XCTAssertEqual(panel?.border, palette.color(.secondaryText).withAlphaComponent(0.22))
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            palette.color(.codeText)
        )
    }

    func testCodeLineNumberingIsOffByDefault() {
        let source = "```swift\nlet x = 1\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let bodyLocation = (source as NSString).range(of: "let x = 1").location

        XCTAssertNil(rendered.attribute(.hiMarkdownCodeLineNumbers, at: bodyLocation, effectiveRange: nil))
    }

    func testCodeBlockLineWrappingIsPresentationOnly() {
        let source = "```swift\nlet longIdentifier = \"abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz\"\n```"
        let wrapped = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                wrapsCodeBlockLines: true
            )
        ).render(source, width: 320)
        let clipped = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                wrapsCodeBlockLines: false
            )
        ).render(source, width: 320)
        let bodyLocation = (source as NSString).range(of: "let longIdentifier").location
        let wrappedParagraph = wrapped.attribute(
            .paragraphStyle,
            at: bodyLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle
        let clippedParagraph = clipped.attribute(
            .paragraphStyle,
            at: bodyLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle

        XCTAssertEqual(wrapped.string, source)
        XCTAssertEqual(clipped.string, source)
        XCTAssertEqual(wrappedParagraph?.lineBreakMode, .byWordWrapping)
        XCTAssertEqual(clippedParagraph?.lineBreakMode, .byClipping)
    }

    func testConfiguredCodeBlockThemeChangesBlockBackground() {
        let source = "```swift\nlet x = 1\n```"
        let light = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, codeBlockTheme: .light)
        ).render(source, width: 800)
        let dark = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, codeBlockTheme: .dark)
        ).render(source, width: 800)
        let location = (source as NSString).range(of: "let x").location

        let lightPanel = light.attribute(
            .hiMarkdownCodeBlock,
            at: location,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground
        let darkPanel = dark.attribute(
            .hiMarkdownCodeBlock,
            at: location,
            effectiveRange: nil
        ) as? MarkdownCodeBlockBackground

        XCTAssertNotNil(lightPanel)
        XCTAssertNotNil(darkPanel)
        XCTAssertNotEqual(lightPanel?.fill, darkPanel?.fill)
    }

    func testConfiguredCodeBlockThemeChangesSyntaxColors() {
        let source = "```swift\nlet x = 1\n```"
        let light = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, codeBlockTheme: .light)
        ).render(source, width: 800)
        let dark = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.18, codeBlockTheme: .dark)
        ).render(source, width: 800)
        let keywordLocation = (source as NSString).range(of: "let").location

        let lightKeyword = light.attribute(.foregroundColor, at: keywordLocation, effectiveRange: nil) as? NSColor
        let darkKeyword = dark.attribute(.foregroundColor, at: keywordLocation, effectiveRange: nil) as? NSColor

        XCTAssertNotEqual(lightKeyword, darkKeyword)
    }
}

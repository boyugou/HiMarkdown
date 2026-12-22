import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Integration coverage for the math-rendering wiring: the renderer arm should
/// install a source-preserving math glyph overlay when a math span/block is
/// concealed (no caret inside it) and leave the literal `$…$` source styled
/// when revealed. The pure converters are unit-tested separately; this guards
/// the renderer glue that the unit tests do not exercise.
@MainActor
final class MarkdownMathAttachmentRenderingTests: XCTestCase {
    /// Math renders as a manually-drawn glyph overlay (inline math →
    /// `.hiMarkdownInlineImageGlyph`, block math → `.hiMarkdownBlockImageGlyph`)
    /// rather than an `NSTextAttachment`, because TextKit 2 strips attachments
    /// off non-U+FFFC characters. Each test renders a single math construct, so
    /// counting overlay occurrences is unambiguous.
    private func glyphCount(_ key: NSAttributedString.Key, in attributed: NSAttributedString) -> Int {
        var count = 0
        let full = NSRange(location: 0, length: attributed.length)
        attributed.enumerateAttribute(key, in: full) { value, _, _ in
            if value != nil { count += 1 }
        }
        return count
    }

    private func isVisuallyConcealed(_ attributed: NSAttributedString, at location: Int) -> Bool {
        let color = attributed.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
        let font = attributed.attribute(.font, at: location, effectiveRange: nil) as? NSFont
        return color == NSColor.clear && (font?.pointSize ?? .greatestFiniteMagnitude) <= 1
    }

    func testConcealedInlineMathInstallsGlyphOverlay() {
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render("Energy $E=mc^2$ here", width: 800, activeRanges: [])
        XCTAssertGreaterThan(glyphCount(.hiMarkdownInlineImageGlyph, in: rendered), 0)
        XCTAssertEqual(rendered.string, "Energy $E=mc^2$ here")
    }

    func testAWideFormulaLeavesRoomForItsNumber() throws {
        let source = "$$\n" + (1...12).map { "x_{\($0)}" }.joined(separator: " + ") + "\n$$"
        let labelWidth = ("(1)" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width
        for width in [CGFloat(300), 361, 420, 640] {
            let rendered = MarkdownAttributeRenderer().render(source, width: width, activeRanges: [])
            let glyph = try XCTUnwrap(rendered.attribute(
                .hiMarkdownBlockImageGlyph, at: 3, effectiveRange: nil
            ) as? MarkdownBlockImageGlyph)
            let left = glyph.originX(width: glyph.drawSize.width, left: 0, right: width)
            XCTAssertGreaterThanOrEqual(left, 0)
            XCTAssertLessThanOrEqual(left + glyph.drawSize.width, width - labelWidth - 8)
        }
    }

    func testANarrowInlineFormulaTakesOnlyItsOwnWidth() throws {
        let rendered = MarkdownAttributeRenderer().render("time $t$ follows", width: 800, activeRanges: [])
        let glyph = try XCTUnwrap(rendered.attribute(
            .hiMarkdownInlineImageGlyph, at: 5, effectiveRange: nil
        ) as? MarkdownInlineImageGlyph)
        let advance = rendered.attributedSubstring(from: NSRange(location: 5, length: 3)).size().width
        XCTAssertEqual(advance, glyph.drawSize.width, accuracy: 1)
    }

    func testPunctuationFollowsAnInlineFormulaDirectly() {
        func advance(_ source: String) -> CGFloat {
            MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
                .attributedSubstring(from: NSRange(location: 5, length: 3)).size().width
        }
        XCTAssertEqual(advance("time $t$, then"), advance("time $t$ then"), accuracy: 0.01)
        XCTAssertGreaterThan(advance("time $t$s then"), advance("time $t$ then"))
    }

    func testDisplayFormulasHaveSpaceAroundThem() throws {
        let rendered = MarkdownAttributeRenderer().render("$$\na\n$$\n\n$$\nb\n$$", width: 800, activeRanges: [])
        let style = try XCTUnwrap(rendered.attribute(.paragraphStyle, at: 3, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertGreaterThanOrEqual(style.paragraphSpacing + style.paragraphSpacingBefore, 12)
    }

    /// The app can be light while the system is dark, and the other way round.
    func testDrawnColorsFollowTheAppearanceOfTheEditor() throws {
        for (name, isDark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
            let editor = makeMarkdownTextViewFocusedEditor()
            editor.window.appearance = NSAppearance(named: name)
            // The caret stays in the first paragraph, away from the formula.
            let source = "Text\n\n$$\na\n$$\n"
            editor.container.updateText(source)
            editor.container.textView.setSelectedRange(NSRange(location: 0, length: 0))
            editor.container.applyMarkdownRendering(preservingSelection: true)
            let glyph = try XCTUnwrap(editor.container.textView.textStorage?.attribute(
                .hiMarkdownBlockImageGlyph, at: (source as NSString).range(of: "a\n$$").location, effectiveRange: nil
            ) as? MarkdownBlockImageGlyph)
            let color = try XCTUnwrap(glyph.equationNumberColor?.usingColorSpace(.sRGB))
            XCTAssertEqual(color.brightnessComponent > 0.5, isDark, "\(name.rawValue)")
        }
    }

    func testRevealedInlineMathKeepsLiteralSource() {
        let source = "Energy $E=mc^2$ here"
        let mathRange = (source as NSString).range(of: "$E=mc^2$")
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: mathRange.location + 2, length: 0)]
        )
        XCTAssertEqual(glyphCount(.hiMarkdownInlineImageGlyph, in: rendered), 0)
    }

    func testRevealedInlineMathSourceUsesThemeCodeTextInsteadOfPurple() {
        let source = "Energy $E=mc^2$ here"
        let mathRange = (source as NSString).range(of: "$E=mc^2$")
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        let renderer = MarkdownAttributeRenderer(settings: settings)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: mathRange.location + 2, length: 0)]
        )

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: mathRange.location + 1, effectiveRange: nil) as? NSColor,
            settings.palette.color(.codeText)
        )
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: mathRange.location + 1, effectiveRange: nil) as? NSColor,
            NSColor.systemPurple
        )
    }

    func testConcealedRenderableBlockMathInstallsGlyphOverlay() {
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render("$$\n\\frac{1}{2}\n$$", width: 800, activeRanges: [])
        XCTAssertGreaterThan(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
        XCTAssertEqual(rendered.string, "$$\n\\frac{1}{2}\n$$")
    }

    func testConcealedIntegralBlockMathInstallsGlyphOverlay() {
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$",
            width: 800,
            activeRanges: []
        )
        XCTAssertGreaterThan(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
    }

    func testConcealedBlockMathScalesWithEditorBodyFontSize() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let small = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 14, lineHeightMultiple: 1.18)
        ).render(source, width: 800, activeRanges: [])
        let large = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 28, lineHeightMultiple: 1.18)
        ).render(source, width: 800, activeRanges: [])

        let smallGlyph = try XCTUnwrap(
            small.attribute(
                .hiMarkdownBlockImageGlyph,
                at: (source as NSString).range(of: "\\int").location,
                effectiveRange: nil
            ) as? MarkdownBlockImageGlyph
        )
        let largeGlyph = try XCTUnwrap(
            large.attribute(
                .hiMarkdownBlockImageGlyph,
                at: (source as NSString).range(of: "\\int").location,
                effectiveRange: nil
            ) as? MarkdownBlockImageGlyph
        )

        XCTAssertGreaterThan(largeGlyph.drawSize.height, smallGlyph.drawSize.height * 1.4)
        XCTAssertGreaterThan(largeGlyph.drawSize.width, smallGlyph.drawSize.width * 1.4)
    }

    func testActiveBlockMathKeepsSourceEditableInsteadOfInstallingBlockImage() {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let bodyLocation = (source as NSString).range(of: "\\int").location
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )
        XCTAssertEqual(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
    }

    func testActiveBlockMathShowsPreviewBelowClosingFence() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let ns = source as NSString
        let bodyLocation = ns.range(of: "\\int").location
        let closingFence = ns.range(of: "$$", options: .backwards)
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )

        let preview = rendered.attribute(.hiMarkdownMathPreview, at: closingFence.location, effectiveRange: nil)
        XCTAssertNotNil(preview, "active display math should render a live preview below the closing fence")
    }

    func testActiveBlockMathSourceUsesQuietMathSourceColorInsteadOfPurpleOrCodeText() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$\n\nNext"
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let bodyLocation = ns.range(of: "\\int").location
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        let renderer = MarkdownAttributeRenderer(settings: settings)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            settings.palette.color(.mathSource)
        )
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            settings.palette.color(.codeText)
        )
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            NSColor.systemPurple
        )

        let panel = try XCTUnwrap(
            rendered.attribute(
                .hiMarkdownCodeBlock,
                at: bodyLocation,
                effectiveRange: nil
            ) as? MarkdownCodeBlockBackground
        )
        XCTAssertEqual(panel.language, "Math")
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: openingFence.location, effectiveRange: nil))
        XCTAssertNotNil(rendered.attribute(.hiMarkdownCodeBlock, at: closingFence.location, effectiveRange: nil))
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownCodeBlock, at: NSMaxRange(closingFence), effectiveRange: nil),
            "active display math should keep the closing paragraph terminator in the rounded panel so the fence and panel repaint as one visual unit"
        )
        XCTAssertNil(
            rendered.attribute(.backgroundColor, at: bodyLocation, effectiveRange: nil),
            "active display math should use the rounded code panel, not ragged per-line AppKit backgrounds"
        )

        let paragraph = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: bodyLocation, effectiveRange: nil) as? NSParagraphStyle
        )
        XCTAssertEqual(paragraph.alignment, .left)
        XCTAssertEqual(paragraph.firstLineHeadIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
        XCTAssertEqual(paragraph.headIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)

        let openingParagraph = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: openingFence.location, effectiveRange: nil) as? NSParagraphStyle
        )
        XCTAssertEqual(openingParagraph.alignment, .left)
        XCTAssertEqual(openingParagraph.firstLineHeadIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
        XCTAssertEqual(openingParagraph.headIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)

        let closingParagraph = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: closingFence.location, effectiveRange: nil) as? NSParagraphStyle
        )
        XCTAssertEqual(closingParagraph.alignment, .left)
        XCTAssertEqual(closingParagraph.firstLineHeadIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
        XCTAssertEqual(closingParagraph.headIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
        XCTAssertGreaterThan(
            closingParagraph.paragraphSpacing,
            22,
            "closing math fence must keep the source indent while reserving preview space"
        )
    }

    func testActiveBlockMathSourceUsesThemeAppropriateQuietAlphaInLightTheme() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let bodyLocation = (source as NSString).range(of: "\\int").location
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .daylight)
        )
        let renderer = MarkdownAttributeRenderer(settings: settings)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            settings.palette.color(.mathSource)
        )
    }

    func testActiveBlockMathSourceUsesConfiguredCodeFont() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let bodyLocation = ns.range(of: "\\int").location
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            codeFontName: "Courier New",
            palette: ThemePalette(theme: .midnight)
        )
        let rendered = MarkdownAttributeRenderer(settings: settings).render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )

        let bodyFont = try XCTUnwrap(rendered.attribute(.font, at: bodyLocation, effectiveRange: nil) as? NSFont)
        let fenceGlyph = try XCTUnwrap(rendered.attribute(
            .hiMarkdownMathFenceGlyph,
            at: openingFence.location,
            effectiveRange: nil
        ) as? MarkdownMathFenceGlyph)
        let expected = try XCTUnwrap(NSFont(name: "Courier New", size: CGFloat(settings.bodyFontSize - 1.5)))

        XCTAssertEqual(bodyFont.familyName, expected.familyName)
        XCTAssertEqual(fenceGlyph.font.familyName, expected.familyName)
    }

    func testActiveBlockMathSourceUsesCustomThemeMathSourceToken() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let bodyLocation = (source as NSString).range(of: "\\int").location
        let theme = EditorTheme(
            name: "Custom Math",
            prefersDarkAppearance: true,
            colors: [
                ThemeColorToken.background.rawValue: "#0D1117",
                ThemeColorToken.text.rawValue: "#E6EDF3",
                ThemeColorToken.mathSource.rawValue: "#B8C7D9"
            ]
        )
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: theme)
        )
        let renderer = MarkdownAttributeRenderer(settings: settings)
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            settings.palette.color(.mathSource)
        )
    }

    func testDisplayMathStaysConcealedWhenCaretMovesToFollowingHeading() {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let caret = (source as NSString).range(of: "Blockquote").location
        let body = (source as NSString).range(of: "\\int")
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 1400,
            activeRanges: [NSRange(location: caret, length: 0)]
        )

        XCTAssertGreaterThan(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: body.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertTrue(
            isVisuallyConcealed(rendered, at: body.location + 1),
            "display math source should stay concealed when caret is outside it"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testConcealedDisplayMathClearsSourceBackground() {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let caret = (source as NSString).range(of: "Blockquote").location
        let body = (source as NSString).range(of: "\\int")
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 1400,
            activeRanges: [NSRange(location: caret, length: 0)]
        )

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: body.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertNil(
            rendered.attribute(.backgroundColor, at: body.location, effectiveRange: nil),
            "concealed display math should not leave the raw TeX code-panel background visible"
        )
    }

    func testDisplayMathEquationsAreNumberedSequentiallyAcrossInterveningProse() {
        // `document.blocks` is not source-ordered (math blocks are concatenated
        // at the tail), so the equation-number count must filter the whole array
        // by source position, not take a leading prefix. With prose between two
        // equations, the second must read (2), not (1).
        let source = "$$\na=b\n$$\n\nSome prose.\n\n$$\nc=d\n$$"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])

        var numbers: [Int] = []
        let full = NSRange(location: 0, length: rendered.length)
        rendered.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: full) { value, _, _ in
            if let glyph = value as? MarkdownBlockImageGlyph, let n = glyph.equationNumber {
                numbers.append(n)
            }
        }

        XCTAssertEqual(numbers, [1, 2], "expected sequential equation numbers, got \(numbers)")
    }

    func testDisplayMathEquationNumberUsesThemeSecondaryText() throws {
        let theme = EditorTheme(
            name: "Math Label Test",
            colors: [
                ThemeColorToken.secondaryText.rawValue: "#445566",
                ThemeColorToken.text.rawValue: "#DDEEFF",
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
        let rendered = renderer.render("$$\na=b\n$$", width: 800, activeRanges: [])

        var labelColor: NSColor?
        let full = NSRange(location: 0, length: rendered.length)
        rendered.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: full) { value, _, _ in
            if let glyph = value as? MarkdownBlockImageGlyph, glyph.equationNumber != nil {
                labelColor = glyph.equationNumberColor
            }
        }

        XCTAssertEqual(labelColor, palette.color(.secondaryText).withAlphaComponent(0.82))
    }

    func testConcealedMatrixBlockMathInstallsGlyphOverlay() {
        // A matrix body now renders natively as a grid attachment.
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            "$$\n\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}\n$$",
            width: 800,
            activeRanges: []
        )
        XCTAssertGreaterThan(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
    }

    func testSingleLineAlignBodyInstallsMathJaxGlyphOverlay() {
        // An align body is declined by the native renderer but rendered by the
        // MathJax fallback, so a single-line body installs a math glyph overlay.
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            "$$\n\\begin{align} a &= b \\end{align}\n$$",
            width: 800,
            activeRanges: []
        )
        XCTAssertGreaterThan(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
    }

    func testMultiLineBodyInstallsGlyphOverlayAndCollapsesInterior() {
        // A multi-line body now renders: it installs a math glyph overlay, and
        // the interior lines get a collapsing paragraph style so they do not
        // trail the image as near-empty lines.
        let source = "$$\n\\begin{align}\na &= b \\\\\nc &= d\n\\end{align}\n$$"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])
        XCTAssertGreaterThan(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)

        // An interior line ("c &= d") should carry the collapsed line height.
        let interior = (rendered.string as NSString).range(of: "c &= d")
        XCTAssertNotEqual(interior.location, NSNotFound)
        let style = rendered.attribute(.paragraphStyle, at: interior.location, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertNotNil(style)
        XCTAssertLessThanOrEqual(style?.maximumLineHeight ?? .greatestFiniteMagnitude, 1.0)
        XCTAssertEqual(rendered.string, source)  // source fidelity preserved
    }

    func testFallbackMultilineBlockMathStillCollapsesConcealedInterior() {
        // Whitespace-only math has a non-empty content range but intentionally
        // does not render an image. The reading surface should still collapse
        // its interior lines instead of leaving a tall invisible source block.
        let source = "$$\n   \n   \n$$"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(source, width: 800, activeRanges: [])
        let firstInteriorLine = (source as NSString).range(of: "   \n   ")
        let secondInteriorLineLocation = firstInteriorLine.location + 4

        XCTAssertEqual(glyphCount(.hiMarkdownBlockImageGlyph, in: rendered), 0)
        XCTAssertTrue(isVisuallyConcealed(rendered, at: firstInteriorLine.location))

        let style = rendered.attribute(
            .paragraphStyle,
            at: secondInteriorLineLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle
        XCTAssertLessThanOrEqual(
            style?.maximumLineHeight ?? .greatestFiniteMagnitude,
            1.0,
            "fallback display math should collapse concealed interior lines even when no image is available"
        )
    }

    func testRenderedBlockMathHitTestingTargetsConcealedSourceCarrier() throws {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let textView = container.textView
        container.layoutSubtreeIfNeeded()

        let source = """
        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        After
        """
        let body = (source as NSString).range(of: "\\int")
        let after = (source as NSString).range(of: "After")
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: after.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.layoutSubtreeIfNeeded()
        if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }

        let point = try XCTUnwrap(textView.blockImageGlyphDrawRects().first?.rect.center)
        let carrier = try XCTUnwrap(textView.blockImageGlyphCarrierRange(containing: point))

        XCTAssertEqual(carrier.location, body.location)
        XCTAssertEqual(carrier.length, 1)
    }

    func testConcealedBlockMathClampsDrawWidthToTextColumn() throws {
        // A wide display equation must scale to fit the live text column, not a
        // fixed 680pt cap. The iOS overlay draws the block image at its reserved
        // size without a draw-time clamp, so an over-reserved width overflows and
        // clips on a narrow column.
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi} + \\alpha + \\beta + \\gamma + \\delta + \\epsilon\n$$"
        let bodyLocation = (source as NSString).range(of: "\\int").location

        let wide = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        let narrow = MarkdownAttributeRenderer().render(source, width: 200, activeRanges: [])

        let wideGlyph = try XCTUnwrap(wide.attribute(
            .hiMarkdownBlockImageGlyph,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        let narrowGlyph = try XCTUnwrap(narrow.attribute(
            .hiMarkdownBlockImageGlyph,
            at: bodyLocation,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)

        XCTAssertGreaterThan(
            wideGlyph.drawSize.width,
            200,
            "the equation is naturally wider than the narrow column, so the clamp is meaningful"
        )
        XCTAssertLessThanOrEqual(
            narrowGlyph.drawSize.width,
            201,
            "a narrow text column must clamp the drawn equation width so it does not overflow and clip"
        )
        XCTAssertLessThan(narrowGlyph.drawSize.width, wideGlyph.drawSize.width)
    }

    func testActiveDisplayMathSuppressesPreviewGapAndFenceConcealmentWhenPreviewDrawingDisabled() throws {
        // A host that does not paint the preview-below (iOS) suppresses the gap
        // reservation and the `$$` fence concealment, so editing display math has
        // no dead band and the delimiters stay visible editable source.
        let source = "$$\n\\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}\n$$\n\n# Next\n"
        let ns = source as NSString
        let caret = ns.range(of: "\\int").location
        let openingFence = ns.range(of: "$$")
        let closingFence = ns.range(of: "$$", options: .backwards)

        var renderer = MarkdownAttributeRenderer()
        renderer.drawsActiveMathBlockPreview = false
        let rendered = renderer.render(source, width: 800, activeRanges: [NSRange(location: caret, length: 0)])

        let spacing = (rendered.attribute(
            .paragraphStyle,
            at: closingFence.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.paragraphSpacing ?? 0
        XCTAssertLessThan(spacing, 30, "with preview drawing off, no tall gap is reserved below the active math block")
        XCTAssertNil(
            rendered.attribute(.hiMarkdownMathPreview, at: closingFence.location, effectiveRange: nil),
            "no preview glyph is installed when preview drawing is off"
        )
        XCTAssertNil(
            rendered.attribute(.hiMarkdownMathFenceGlyph, at: openingFence.location, effectiveRange: nil),
            "the $$ fence is not concealed behind an unpainted glyph"
        )
        XCTAssertNotEqual(
            rendered.attribute(.foregroundColor, at: openingFence.location, effectiveRange: nil) as? NSColor,
            NSColor.clear,
            "the $$ delimiter stays visible source instead of rendering as an empty line"
        )
    }
}

private extension NSRect {
    var center: NSPoint { NSPoint(x: midX, y: midY) }
}

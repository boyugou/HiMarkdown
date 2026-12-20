import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownActiveMathLayoutTests: XCTestCase {
    @MainActor
    func testActiveDisplayMathFenceGlyphsAlignInTextLayout() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$"
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 520)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let openingX = try glyphMinX(for: openingFence, layoutManager: layoutManager, textContainer: textContainer)
        let closingX = try glyphMinX(for: closingFence, layoutManager: layoutManager, textContainer: textContainer)
        XCTAssertEqual(openingX, closingX, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathFenceGlyphsAlignInDocumentContext() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let openingX = try glyphMinX(for: openingFence, layoutManager: layoutManager, textContainer: textContainer)
        let closingX = try glyphMinX(for: closingFence, layoutManager: layoutManager, textContainer: textContainer)
        XCTAssertEqual(openingX, closingX, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathFenceGlyphLocationsAlignInDocumentContext() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let openingX = try glyphVisualX(
            for: openingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let closingX = try glyphVisualX(
            for: closingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)

        XCTAssertEqual(openingX, closingX, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(openingX, panel.minX + 14)
        XCTAssertGreaterThanOrEqual(closingX, panel.minX + 14)
    }

    @MainActor
    func testActiveDisplayMathSourceLinesShareOneVisualColumn() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let openingX = try glyphVisualX(
            for: openingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let bodyX = try glyphVisualX(
            for: body,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let closingX = try glyphVisualX(
            for: closingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let expectedX = panel.minX
            - MarkdownCodeBlockMetrics.panelHorizontalMargin
            + MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset

        XCTAssertEqual(openingX, expectedX, accuracy: 0.5)
        XCTAssertEqual(bodyX, expectedX, accuracy: 0.5)
        XCTAssertEqual(closingX, expectedX, accuracy: 0.5)
        XCTAssertEqual(openingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertEqual(closingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathPanelKeepsClosingFenceInTheSamePaddedSourceColumn() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingX = try glyphVisualX(
            for: openingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let closingX = try glyphVisualX(
            for: closingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        func glyphRect(for range: NSRange) throws -> NSRect {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            XCTAssertNotEqual(glyphRange.location, NSNotFound)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textView.textContainerOrigin.x
            rect.origin.y += textView.textContainerOrigin.y
            return rect
        }

        XCTAssertTrue(panel.contains(try glyphRect(for: openingFence)))
        XCTAssertTrue(panel.contains(try glyphRect(for: body)))
        XCTAssertTrue(panel.contains(try glyphRect(for: closingFence)))
        XCTAssertGreaterThan(openingX, panel.minX)
        XCTAssertGreaterThan(closingX, panel.minX)
        XCTAssertEqual(openingX, closingX, accuracy: 0.5)
        XCTAssertEqual(openingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertEqual(closingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathFenceOverlayDrawRectsSharePanelColumn() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let drawItems = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(drawItems.count, 2)

        let opening = try XCTUnwrap(drawItems.first { $0.glyph.role == .opening })
        let closing = try XCTUnwrap(drawItems.first { $0.glyph.role == .closing })
        let expectedX = panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset

        XCTAssertEqual(opening.rect.minX, expectedX, accuracy: 0.5)
        XCTAssertEqual(closing.rect.minX, expectedX, accuracy: 0.5)
        XCTAssertTrue(panel.contains(opening.rect))
        XCTAssertTrue(panel.contains(closing.rect))
    }

    @MainActor
    func testActiveDisplayMathFenceOverlaysStayOnTheirSourceRows() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let drawItems = textView.mathFenceGlyphDrawRects()
        let opening = try XCTUnwrap(drawItems.first { $0.glyph.role == .opening })
        let closing = try XCTUnwrap(drawItems.first { $0.glyph.role == .closing })

        XCTAssertEqual(opening.rect.minY, opening.sourceRect.minY, accuracy: 0.5)
        XCTAssertEqual(closing.rect.minY, closing.sourceRect.minY, accuracy: 0.5)
        XCTAssertTrue(panel.contains(opening.rect))
        XCTAssertTrue(panel.contains(closing.rect))
        XCTAssertEqual(opening.rect.minX, closing.rect.minX, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathFenceCleanupCoversFullPanelRows() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_100, height: 700))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_100, height: 700)
        textView.textContainer?.size = NSSize(width: 1_040, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let drawItems = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(drawItems.count, 2)

        for item in drawItems {
            XCTAssertLessThanOrEqual(item.cleanupRect.minX, panel.minX + 0.5)
            XCTAssertGreaterThanOrEqual(
                item.cleanupRect.maxX,
                panel.maxX - 0.5,
                "math fence cleanup should clear the whole active panel row before redrawing the aligned delimiter"
            )
        }
    }

    @MainActor
    func testActiveDisplayMathPanelContainsClosingFenceLineFragment() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let glyphRange = layoutManager.glyphRange(forCharacterRange: closingFence, actualCharacterRange: nil)
        XCTAssertNotEqual(glyphRange.location, NSNotFound)
        var lineFragment = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        lineFragment.origin.x += textView.textContainerOrigin.x
        lineFragment.origin.y += textView.textContainerOrigin.y

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        XCTAssertLessThanOrEqual(panel.minY, lineFragment.minY)
        XCTAssertGreaterThanOrEqual(
            panel.maxY,
            lineFragment.maxY,
            "the active math source panel should contain the entire closing-fence line, so the lower $$ does not read as detached from the editable block"
        )
    }

    func testActiveMathPreviewGeometryUsesPanelSourceColumn() {
        let panel = NSRect(x: 88, y: 40, width: 1_424, height: 128)
        let edges = MarkdownActiveMathPreviewGeometry.previewEdges(
            panelRect: panel,
            fallback: (left: 0, right: 10)
        )

        XCTAssertEqual(edges.left, panel.minX + MarkdownCodeBlockMetrics.activeMathSourceInnerInset)
        XCTAssertEqual(edges.right, panel.maxX - MarkdownCodeBlockMetrics.activeMathSourceInnerInset)
    }

    func testActiveMathSourceGutterHasEnoughOpticalBreathingRoom() {
        XCTAssertGreaterThanOrEqual(
            MarkdownCodeBlockMetrics.activeMathSourceInnerInset,
            32,
            "display-math fences need a wider source gutter than regular code so the opening and closing $$ read as aligned inside the same rounded panel"
        )
    }

    func testActiveMathPreviewGeometryFallsBackWhenPanelIsTooNarrow() {
        let edges = MarkdownActiveMathPreviewGeometry.previewEdges(
            panelRect: NSRect(x: 20, y: 0, width: 10, height: 30),
            fallback: (left: 7, right: 17)
        )

        XCTAssertEqual(edges.left, 7)
        XCTAssertEqual(edges.right, 17)
    }

    func testActiveMathPreviewSeparatorSitsBelowTheSourcePanel() {
        let panel = NSRect(x: 88, y: 40, width: 1_424, height: 128)
        let closingFence = NSRect(x: 106, y: 132, width: 24, height: 22)
        let separatorY = MarkdownActiveMathPreviewGeometry.separatorY(
            panelRect: panel,
            closingFenceRect: closingFence
        )

        XCTAssertGreaterThan(
            separatorY,
            panel.maxY,
            "the preview divider should read as the boundary below the editable math source panel, not as a line inside it"
        )
    }

    func testActiveMathFenceColumnIgnoresLaidOutSourceDrift() {
        let panel = NSRect(x: 88, y: 40, width: 1_424, height: 128)
        let expected = panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset
        let openingSource = NSRect(x: expected + 18, y: 56, width: 22, height: 20)
        let closingSource = NSRect(x: expected - 28, y: 96, width: 22, height: 20)

        let column = MarkdownActiveMathFenceGeometry.alignedColumnX(
            panelRect: panel,
            sourceRects: [openingSource, closingSource]
        )

        XCTAssertEqual(
            column,
            expected,
            accuracy: 0.5,
            "when TextKit lays one fence farther right than another, both overlays should stay pinned to the panel source column"
        )
    }

    @MainActor
    func testActiveDisplayMathSourceLinesShareOneVisualColumnAtEOF() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let openingX = try glyphVisualX(
            for: openingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let bodyX = try glyphVisualX(
            for: body,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let closingX = try glyphVisualX(
            for: closingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let expectedX = panel.minX
            - MarkdownCodeBlockMetrics.panelHorizontalMargin
            + MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset

        XCTAssertEqual(openingX, expectedX, accuracy: 0.5)
        XCTAssertEqual(bodyX, expectedX, accuracy: 0.5)
        XCTAssertEqual(closingX, expectedX, accuracy: 0.5)
        XCTAssertEqual(openingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertEqual(closingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathSourceLinesIgnoreCodeLineNumberGutter() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            showsCodeBlockLineNumbers: true
        )
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        XCTAssertNil(textView.textStorage?.attribute(
            .hiMarkdownCodeLineNumbers,
            at: body.location,
            effectiveRange: nil
        ))
        XCTAssertNil(textView.textStorage?.attribute(
            .hiMarkdownCodeLineNumbers,
            at: openingFence.location,
            effectiveRange: nil
        ))
        XCTAssertNil(textView.textStorage?.attribute(
            .hiMarkdownCodeLineNumbers,
            at: closingFence.location,
            effectiveRange: nil
        ))

        let openingX = try glyphVisualX(
            for: openingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let bodyX = try glyphVisualX(
            for: body,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let closingX = try glyphVisualX(
            for: closingFence,
            layoutManager: layoutManager,
            textContainer: textContainer,
            textView: textView
        )
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let expectedX = panel.minX
            - MarkdownCodeBlockMetrics.panelHorizontalMargin
            + MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset

        XCTAssertEqual(openingX, expectedX, accuracy: 0.5)
        XCTAssertEqual(bodyX, expectedX, accuracy: 0.5)
        XCTAssertEqual(closingX, expectedX, accuracy: 0.5)
        XCTAssertEqual(openingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertEqual(closingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
    }

    @MainActor
    func testActiveDisplayMathFenceStyleCoversEntireClosingParagraph() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$\n\nNext"
        let ns = source as NSString
        let bodyLocation = ns.range(of: "\\int").location
        let closingFence = ns.range(of: "$$", options: .backwards)
        let closingLine = ns.lineRange(for: closingFence)

        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.render(
            source,
            width: 900,
            activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )

        let styleAtFence = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: closingFence.location, effectiveRange: nil) as? NSParagraphStyle
        )
        let styleAtLineBreak = try XCTUnwrap(
            rendered.attribute(.paragraphStyle, at: NSMaxRange(closingFence), effectiveRange: nil) as? NSParagraphStyle
        )
        XCTAssertEqual(styleAtFence.firstLineHeadIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
        XCTAssertEqual(styleAtLineBreak.firstLineHeadIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
        XCTAssertEqual(closingLine.length, 3)
    }

    func testPartialActiveDisplayMathDelimiterRenderKeepsClosingFenceOverlay() throws {
        let source = "$$\n\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}\n$$\n\nNext"
        let ns = source as NSString
        let bodyLocation = ns.range(of: "\\int").location
        let closingFence = ns.range(of: "$$", options: .backwards)
        let closingLine = ns.lineRange(for: closingFence)
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)

        let rendered = renderer.render(
            document: document,
            width: 900,
            activeRanges: [NSRange(location: bodyLocation, length: 0)],
            restrictedTo: closingLine
        )

        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: closingFence.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownMathFenceGlyph, at: closingFence.location, effectiveRange: nil),
            "partial renders of the closing delimiter line must not expose the raw $$ at its TextKit source column"
        )
    }

    @MainActor
    func testActiveDisplayMathFenceOverlaysAreComputedWhenDirtyRectIsOnlyPanel() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_100, height: 700))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_100, height: 700)
        textView.textContainer?.size = NSSize(width: 1_040, height: 1_000_000)
        container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let panelOnlyDrawItems = textView.mathFenceGlyphDrawRects(in: panel)

        XCTAssertEqual(panelOnlyDrawItems.count, 2)
        XCTAssertNotNil(panelOnlyDrawItems.first { $0.glyph.role == .opening })
        XCTAssertNotNil(panelOnlyDrawItems.first { $0.glyph.role == .closing })
    }

    private func glyphMinX(
        for range: NSRange,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) throws -> CGFloat {
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        XCTAssertNotEqual(glyphRange.location, NSNotFound)
        return layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer).minX
    }

    @MainActor
    private func glyphVisualX(
        for range: NSRange,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        textView: MarkdownTextView
    ) throws -> CGFloat {
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        XCTAssertNotEqual(glyphRange.location, NSNotFound)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        return textView.textContainerOrigin.x + line.minX + layoutManager.location(forGlyphAt: glyphRange.location).x
    }
}

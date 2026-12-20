import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownActiveMathPanelLayoutTests: XCTestCase {
    func testPreviewImageFitsWhenTheLivePanelIsNarrowerThanTheRenderedPreview() throws {
        let size = NSSize(width: 48, height: 24)
        let rect = try XCTUnwrap(MarkdownActiveMathPreviewGeometry.imageRect(
            for: size, separatorY: 50, edges: (left: 40, right: 58)
        ))

        XCTAssertEqual(rect, NSRect(x: 40, y: 60, width: 18, height: 9))
        XCTAssertNil(MarkdownActiveMathPreviewGeometry.imageRect(
            for: size, separatorY: 50, edges: (left: 40, right: 40)
        ))
    }

    func testActiveDisplayMathPanelContainsBothFenceLines() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)

        let source = """
        Intro

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let openingFence = ns.range(of: "$$")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let body = ns.range(of: "\\int")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        func rect(for range: NSRange) -> NSRect {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textView.textContainerOrigin.x
            rect.origin.y += textView.textContainerOrigin.y
            return rect
        }

        let panels = textView.codeBlockPanels()
        let panel = try XCTUnwrap(panels.first?.rect)
        XCTAssertEqual(panels.count, 1)
        XCTAssertTrue(panel.contains(rect(for: openingFence)))
        XCTAssertTrue(panel.contains(rect(for: body)))
        XCTAssertTrue(panel.contains(rect(for: closingFence)))

        let closingLinePanels = textView.codeBlockPanels(in: rect(for: closingFence).insetBy(dx: -4, dy: -4))
        let closingLinePanel = try XCTUnwrap(closingLinePanels.first?.rect)
        XCTAssertEqual(closingLinePanels.count, 1)
        XCTAssertTrue(closingLinePanel.contains(rect(for: openingFence)))
        XCTAssertTrue(closingLinePanel.contains(rect(for: body)))
        XCTAssertTrue(closingLinePanel.contains(rect(for: closingFence)))
    }

    func testActiveDisplayMathPanelKeepsBreathingRoomBelowClosingFence() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)

        let source = """
        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        Next paragraph
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let glyphRange = layoutManager.glyphRange(forCharacterRange: closingFence, actualCharacterRange: nil)
        var closingRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        closingRect.origin.x += textView.textContainerOrigin.x
        closingRect.origin.y += textView.textContainerOrigin.y

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        XCTAssertGreaterThanOrEqual(
            panel.maxY - closingRect.maxY,
            16,
            "the closing math fence needs enough bottom padding to read as inside the editable source panel, not detached above the rendered preview"
        )
    }

    func testActiveDisplayMathPreviewKeepsMarginAboveFollowingParagraph() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)

        let source = """
        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        Next paragraph
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let next = ns.range(of: "Next paragraph")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        func rect(for range: NSRange) -> NSRect {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.y += textView.textContainerOrigin.y
            return rect
        }

        let closingRect = rect(for: closingFence)
        let preview = try XCTUnwrap(
            textView.textStorage?.attribute(
                .hiMarkdownMathPreview,
                at: closingFence.location,
                effectiveRange: nil
            ) as? MarkdownMathPreviewGlyph
        )
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let separatorY = MarkdownActiveMathPreviewGeometry.separatorY(panelRect: panel, closingFenceRect: closingRect)
        // Mirror `drawActiveMathPreviewImage`: image sits 10pt below the separator.
        let previewBottom = separatorY + 10 + preview.drawSize.height
        let nextParagraphTop = rect(for: next).minY

        XCTAssertGreaterThanOrEqual(
            nextParagraphTop - previewBottom,
            8,
            "the rendered math preview must keep a clear gap above the following paragraph instead of overrunning into it"
        )
    }

    func testActiveDisplayMathFencesStayConcealedAfterDelimiterStyling() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        let closingFence = ns.range(of: "$$", options: .backwards)
        let body = ns.range(of: "\\int")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(textView.textStorage)
        for fence in [openingFence, closingFence] {
            let color = try XCTUnwrap(storage.attribute(
                .foregroundColor,
                at: fence.location,
                effectiveRange: nil
            ) as? NSColor)
            XCTAssertEqual(color, NSColor.clear)
            XCTAssertNotNil(storage.attribute(.hiMarkdownMathFenceGlyph, at: fence.location, effectiveRange: nil))
        }
    }

    func testActiveDisplayMathFencesKeepConsistentPanelInset() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        let closingFence = ns.range(of: "$$", options: .backwards)
        let body = ns.range(of: "\\int")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        func glyphMinX(for range: NSRange) -> CGFloat {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textView.textContainerOrigin.x
            return rect.minX
        }

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingInset = glyphMinX(for: openingFence) - panel.minX
        let bodyInset = glyphMinX(for: body) - panel.minX
        let closingInset = glyphMinX(for: closingFence) - panel.minX

        XCTAssertEqual(openingInset, closingInset, accuracy: 0.5)
        XCTAssertEqual(openingInset, bodyInset, accuracy: 0.5)
        XCTAssertEqual(openingInset, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertGreaterThan(
            openingInset,
            MarkdownCodeBlockMetrics.sourceHorizontalInset,
            "active math uses a roomier source gutter than regular code blocks so the fence column does not visually crowd the rounded panel edge"
        )
    }

    func testSelectionOnlyEnteringDisplayMathKeepsFenceColumnsAligned() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        let closingFence = ns.range(of: "$$", options: .backwards)
        let body = ns.range(of: "\\int")
        let outside = ns.range(of: "Blockquote")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: outside.location, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        func visualX(for range: NSRange) throws -> CGFloat {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            XCTAssertNotEqual(glyphRange.location, NSNotFound)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            return textView.textContainerOrigin.x + line.minX + layoutManager.location(forGlyphAt: glyphRange.location)
                .x
        }

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingX = try visualX(for: openingFence)
        let closingX = try visualX(for: closingFence)

        XCTAssertEqual(openingX, closingX, accuracy: 0.5)
        XCTAssertEqual(openingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertEqual(closingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
    }

    func testEditingInsideDisplayMathKeepsFenceColumnsAligned() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let body = ns.range(of: "e^{-x^2}")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 3, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        textView.textStorage?.replaceCharacters(in: NSRange(location: body.location + 3, length: 0), with: " ")
        editor.container.recordPendingSourceEdit(affectedRange: NSRange(location: body.location + 3, length: 0))
        textView.setSelectedRange(NSRange(location: body.location + 4, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let edited = textView.string as NSString
        let openingFence = edited.range(of: "$$")
        let closingFence = edited.range(of: "$$", options: .backwards)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        func visualX(for range: NSRange) throws -> CGFloat {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            XCTAssertNotEqual(glyphRange.location, NSNotFound)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            return textView.textContainerOrigin.x + line.minX + layoutManager.location(forGlyphAt: glyphRange.location)
                .x
        }

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingX = try visualX(for: openingFence)
        let closingX = try visualX(for: closingFence)

        XCTAssertEqual(openingX, closingX, accuracy: 0.5)
        XCTAssertEqual(openingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
        XCTAssertEqual(closingX - panel.minX, MarkdownCodeBlockMetrics.activeMathSourceInnerInset, accuracy: 0.5)
    }

    func testActiveDisplayMathFenceOverlayDrawsBothDelimitersInPanelSourceColumn() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let overlays = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(overlays.count, 2)
        XCTAssertTrue(overlays.allSatisfy { $0.text == "$$" })
        for overlay in overlays {
            XCTAssertEqual(
                overlay.rect.minX,
                panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset,
                accuracy: 0.5
            )
            XCTAssertGreaterThanOrEqual(overlay.rect.minX, panel.minX)
            XCTAssertLessThanOrEqual(overlay.rect.maxX, panel.maxX)
        }
    }

    func testActiveDisplayMathFenceOverlayUsesSourceColumn() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let openingFence = ns.range(of: "$$")
        let closingFence = ns.range(of: "$$", options: .backwards)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let overlays = textView.mathFenceGlyphDrawRects()
        let opening = try XCTUnwrap(overlays.first { $0.range.location == openingFence.location })
        let closing = try XCTUnwrap(overlays.first { $0.range.location == closingFence.location })

        XCTAssertEqual(
            opening.rect.minX,
            panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset,
            accuracy: 0.5
        )
        XCTAssertEqual(closing.rect.minX, opening.rect.minX, accuracy: 0.5)
        XCTAssertEqual(
            opening.rect.minX,
            panel.minX + MarkdownCodeBlockMetrics.activeMathSourceInnerInset,
            accuracy: 0.5,
            "math fences should share the editable formula source column so the active math panel reads as one aligned source surface"
        )
    }

    func testActiveDisplayMathFenceOverlayDoesNotFallBackToRawTextKitColumnWithoutPanelAnchor() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(textView.textStorage)
        storage.removeAttribute(.hiMarkdownCodeBlock, range: NSRange(location: 0, length: storage.length))
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        XCTAssertTrue(
            textView.mathFenceGlyphDrawRects().isEmpty,
            "an active math fence must not draw in its raw TextKit column when the rounded source panel anchor is unavailable"
        )
    }

    func testActiveDisplayMathFenceOverlaysClearRawTextKitGlyphsBeforeRedrawing() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let overlays = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(overlays.count, 2)
        for overlay in overlays {
            XCTAssertTrue(
                overlay.cleanupRect.contains(overlay.sourceRect),
                "math fence drawing must erase the raw TextKit glyph first so a stale closing delimiter cannot remain in the old column"
            )
            XCTAssertTrue(
                overlay.cleanupRect.width >= overlay.sourceRect.width + 2,
                "cleanup needs a small horizontal pad to cover antialiased glyph edges"
            )
        }
    }

    func testActiveDisplayMathFenceCleanupCoversPanelLeadingEdgeToEraseStaleRawFence() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let overlays = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(overlays.count, 2)
        for overlay in overlays {
            XCTAssertLessThanOrEqual(
                overlay.cleanupRect.minX,
                panel.minX + 0.5,
                "cleanup must cover from the panel leading edge so a stale raw '$$' cannot remain left of the aligned source column"
            )
            XCTAssertGreaterThanOrEqual(
                overlay.cleanupRect.maxX,
                overlay.rect.maxX,
                "cleanup must still cover the aligned overlay column"
            )
        }
    }

    func testActiveDisplayMathFenceCleanupUsesCanvasFillOutsidePanel() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let closing = try XCTUnwrap(
            textView.mathFenceGlyphDrawRects().first { $0.range.location == closingFence.location }
        )

        XCTAssertGreaterThanOrEqual(closing.cleanupOperations.count, 2)
        let canvasFill = editor.container.renderSettings.palette.color(.background)
        let canvasFillOperations = closing.cleanupOperations.filter { $0.fill == canvasFill }
        XCTAssertTrue(
            canvasFillOperations.allSatisfy { !$0.rect.intersects(panel) },
            "canvas fill should only be used outside the rounded source panel; otherwise stale closing '$$' cleanup paints an off-panel stripe"
        )

        let panelFillOperations = closing.cleanupOperations.filter { $0.fill == closing.cleanupFill }
        XCTAssertFalse(panelFillOperations.isEmpty)
        XCTAssertTrue(
            panelFillOperations.allSatisfy { panel.contains($0.rect) },
            "panel fill should not be used outside the rounded source panel; otherwise stale closing '$$' cleanup paints an off-panel stripe"
        )
    }

    func testActiveDisplayMathFenceCleanupSplitsRawFenceFillAtPanelBoundary() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let closing = try XCTUnwrap(
            textView.mathFenceGlyphDrawRects().first { $0.range.location == closingFence.location }
        )

        let canvasFill = editor.container.renderSettings.palette.color(.background)
        let canvasOperations = closing.cleanupOperations.filter { $0.fill == canvasFill }
        XCTAssertTrue(
            canvasOperations.allSatisfy { !$0.rect.intersects(panel) },
            "raw math-fence cleanup must not paint the app background inside the rounded source panel; panel-interior cleanup should use the panel fill so the closing '$$' reads aligned with the opening '$$'"
        )

        let panelFillOperations = closing.cleanupOperations.filter { $0.fill == closing.cleanupFill }
        XCTAssertTrue(
            panelFillOperations.contains { $0.rect.intersects(closing.sourceRect) },
            "when the raw closing '$$' lies inside the active math panel, that source rect must be cleaned with the panel fill"
        )
    }

    func testActiveDisplayMathFenceCleanupClearsStaleDelimiterPixelsAcrossFenceRows() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let closing = try XCTUnwrap(
            textView.mathFenceGlyphDrawRects().first { $0.range.location == closingFence.location }
        )
        let staleRawDelimiterPoint = NSPoint(
            x: panel.minX - MarkdownCodeBlockMetrics.panelHorizontalMargin / 2,
            y: closing.rect.midY
        )
        let canvasFill = editor.container.renderSettings.palette.color(.background)

        XCTAssertTrue(
            closing.cleanupOperations.contains { $0.fill == canvasFill && $0.rect.contains(staleRawDelimiterPoint) },
            "active math fence redraw should clear the whole delimiter row outside the panel so stale raw '$$' pixels cannot remain visually left of the aligned overlay"
        )
    }

    func testActiveDisplayMathFenceCleanupRestoresPanelBorder() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first)
        let overlays = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(overlays.count, 2)

        for overlay in overlays {
            XCTAssertEqual(overlay.panelRect, panel.rect)
            XCTAssertEqual(overlay.panelBorder, panel.style.border)
        }
    }

    func testActiveDisplayMathFenceOverlaysStayInsideSourcePanel() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let overlays = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(overlays.count, 2)
        for overlay in overlays {
            XCTAssertTrue(
                panel.insetBy(dx: -0.5, dy: -0.5).contains(overlay.rect),
                "math fence overlay should render inside the active math panel"
            )
        }
    }

    func testActiveDisplayMathFenceOverlaysStayOnSourceRowsWithinPanel() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let overlays = textView.mathFenceGlyphDrawRects()
        XCTAssertEqual(overlays.count, 2)

        for overlay in overlays {
            XCTAssertEqual(overlay.rect.minY, overlay.sourceRect.minY, accuracy: 0.5)
            XCTAssertTrue(
                panel.insetBy(dx: -0.5, dy: -0.5).contains(overlay.rect),
                "math fence overlay should stay visually attached to its real source row while remaining inside the active math panel"
            )
        }
    }

    func testActiveDisplayMathFenceOverlaysShareColumnWithoutFixedVerticalAnchors() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        let closingFence = ns.range(of: "$$", options: .backwards)
        let body = ns.range(of: "\\int")
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let overlays = textView.mathFenceGlyphDrawRects()
        let opening = try XCTUnwrap(overlays.first { $0.range.location == openingFence.location })
        let closing = try XCTUnwrap(overlays.first { $0.range.location == closingFence.location })

        XCTAssertEqual(opening.rect.minY, opening.sourceRect.minY, accuracy: 0.5)
        XCTAssertEqual(closing.rect.minY, closing.sourceRect.minY, accuracy: 0.5)
        XCTAssertTrue(panel.contains(opening.rect))
        XCTAssertTrue(panel.contains(closing.rect))
        XCTAssertEqual(opening.rect.minX, closing.rect.minX, accuracy: 0.5)
    }

    func testActiveDisplayMathFenceOverlaysIgnorePreviewSpacingWhenPlacingClosingFence() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let overlays = textView.mathFenceGlyphDrawRects()
        let closing = try XCTUnwrap(overlays.first { $0.range.location == closingFence.location })

        XCTAssertEqual(
            closing.rect.minY,
            closing.sourceRect.minY,
            accuracy: 0.5,
            "the closing '$$' should stay optically attached to its source row instead of being pulled down by preview spacing"
        )
    }

    func testPartialMathFenceOverlayDrawUsesFullPanelGeometry() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let closingGlyphRange = layoutManager.glyphRange(forCharacterRange: closingFence, actualCharacterRange: nil)
        var closingRect = layoutManager.boundingRect(forGlyphRange: closingGlyphRange, in: textContainer)
        closingRect.origin.x += textView.textContainerOrigin.x
        closingRect.origin.y += textView.textContainerOrigin.y

        let overlays = textView.mathFenceGlyphDrawRects(in: closingRect.insetBy(dx: -4, dy: -4))
        let closingOverlay = try XCTUnwrap(overlays.first { $0.range.location == closingFence.location })
        XCTAssertEqual(
            closingOverlay.rect.minX,
            panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset,
            accuracy: 0.5
        )
        XCTAssertTrue(
            panel.insetBy(dx: -0.5, dy: -0.5).contains(closingOverlay.rect),
            "partial repaint of the closing fence should use the full active math panel, not the raw TextKit line rect"
        )
    }

    func testPartialMathFenceOverlayDrawRunsWhenOnlyRawClosingFenceIsDirty() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let fullOverlay = try XCTUnwrap(
            textView.mathFenceGlyphDrawRects().first { $0.range.location == closingFence.location }
        )
        let rawOnlyDirtyRect = fullOverlay.sourceRect.insetBy(dx: -1, dy: -1)

        let overlays = textView.mathFenceGlyphDrawRects(in: rawOnlyDirtyRect)
        let closingOverlay = try XCTUnwrap(
            overlays.first { $0.range.location == closingFence.location },
            "a repaint clipped to the raw TextKit closing fence still needs to erase stale source glyphs and redraw the aligned overlay"
        )
        XCTAssertEqual(
            closingOverlay.rect.minX,
            panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset,
            accuracy: 0.5
        )
        XCTAssertTrue(closingOverlay.cleanupRect.contains(fullOverlay.sourceRect))
    }

    func testPartialMathFenceOverlayRedrawsBothFencesWhenSourcePanelIsDirty() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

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
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingRowDirtyRect = NSRect(x: panel.minX, y: panel.minY, width: panel.width, height: 32)
        let overlays = textView.mathFenceGlyphDrawRects(in: openingRowDirtyRect)

        XCTAssertEqual(overlays.count, 2)
        for overlay in overlays {
            XCTAssertEqual(
                overlay.rect.minX,
                panel.minX + MarkdownCodeBlockMetrics.activeMathFenceGlyphInset,
                accuracy: 0.5
            )
            XCTAssertLessThanOrEqual(overlay.cleanupRect.minX, panel.minX)
            XCTAssertGreaterThanOrEqual(overlay.cleanupRect.maxX, panel.maxX - 0.5)
        }
    }

    func testPartialRenderInvalidationCoversFullMathFenceLineWidth() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let invalidation = try XCTUnwrap(textView.partialRenderInvalidationRect(forCharacterRange: closingFence))
        XCTAssertLessThanOrEqual(invalidation.minX, textView.textContainerOrigin.x - 7.5)
        XCTAssertGreaterThanOrEqual(
            invalidation.maxX,
            textView.textContainerOrigin.x + textContainer.size.width + 7.5,
            "partial math restyles must repaint the whole line width so stale fence pixels from the old indent cannot remain visible"
        )
    }

    func testPartialRenderInvalidationCoversActiveMathPreviewImage() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)

        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        editor.container.updateText(source)
        textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let glyphRange = layoutManager.glyphRange(forCharacterRange: closingFence, actualCharacterRange: nil)
        var closingRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        closingRect.origin.x += textView.textContainerOrigin.x
        closingRect.origin.y += textView.textContainerOrigin.y

        let preview = try XCTUnwrap(
            textView.textStorage?.attribute(
                .hiMarkdownMathPreview,
                at: closingFence.location,
                effectiveRange: nil
            ) as? MarkdownMathPreviewGlyph
        )
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let separatorY = MarkdownActiveMathPreviewGeometry.separatorY(panelRect: panel, closingFenceRect: closingRect)
        let previewBottom = separatorY + 10 + preview.drawSize.height

        let invalidation = try XCTUnwrap(textView.partialRenderInvalidationRect(forCharacterRange: closingFence))
        XCTAssertGreaterThanOrEqual(
            invalidation.maxY,
            previewBottom,
            "removing an active math preview must dirty the drawn preview image area, otherwise the old rendered equation can remain as stale pixels"
        )
    }
}

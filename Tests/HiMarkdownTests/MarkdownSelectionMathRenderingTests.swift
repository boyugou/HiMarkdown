import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSelectionMathRenderingTests: XCTestCase {
    @MainActor
    func testEditorDrawClearsCanvasBeforePaintingManualMathOverlays() throws {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 240, height: 140))
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        let textView = container.textView
        textView.frame = container.bounds

        let rect = NSRect(x: 0, y: 0, width: 80, height: 60)
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(rect.width),
            pixelsHigh: Int(rect.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        let rep = try XCTUnwrap(bitmap)
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.systemPink.setFill()
        rect.fill()
        textView.drawEditorCanvasBackground(in: rect)
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        let pixel = try XCTUnwrap(rep.colorAt(x: 10, y: 10)?.usingColorSpace(.sRGB))
        let expected = try XCTUnwrap(textView.editorCanvasBackgroundColor.usingColorSpace(.sRGB))
        XCTAssertEqual(pixel.redComponent, expected.redComponent, accuracy: 0.01)
        XCTAssertEqual(pixel.greenComponent, expected.greenComponent, accuracy: 0.01)
        XCTAssertEqual(pixel.blueComponent, expected.blueComponent, accuracy: 0.01)
        XCTAssertEqual(pixel.alphaComponent, 1.0, accuracy: 0.01)
    }

    @MainActor
    func testMovingSelectionFromDisplayMathToPreviousParagraphRemovesActivePreview() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let inlineSentence = ns.range(of: "display block")
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)

        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        container.textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        container.textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)

        container.textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        var storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertNotNil(storage.attribute(.hiMarkdownMathPreview, at: closingFence.location, effectiveRange: nil))
        XCTAssertNil(storage.attribute(.hiMarkdownBlockImageGlyph, at: body.location, effectiveRange: nil))

        container.textView.setSelectedRange(NSRange(location: inlineSentence.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        storage = try XCTUnwrap(container.textView.textStorage)

        XCTAssertNil(
            storage.attribute(.hiMarkdownMathPreview, at: closingFence.location, effectiveRange: nil),
            "leaving a display-math block must clear the active preview attached to its closing fence"
        )
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: body.location, effectiveRange: nil),
            "the concealed display-math body should keep exactly one reading-mode rendered equation"
        )
        XCTAssertEqual(container.textView.blockImageGlyphDrawRects().count, 1)
    }

    func testPartialRenderInvalidatesOldOverlaysBeforeApplyingNewAttributes() throws {
        let path = "Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderingApplication.swift"
        let source = try String(contentsOfFile: path, encoding: .utf8)
        let oldOverlayInvalidation = try XCTUnwrap(source.range(of: "textView.invalidateRenderedGlyphOverlays("))
        let partialApply = try XCTUnwrap(source.range(of: "applyRenderedAttributes(from: piece.attributed, to: storage, in: window)"))

        XCTAssertLessThan(
            oldOverlayInvalidation.lowerBound,
            partialApply.lowerBound,
            "selection-only renders must invalidate old manual overlays before replacing attributes, otherwise removed active math previews can remain on screen"
        )
        XCTAssertTrue(source.contains("let activeMathPreviewCandidateRanges = activeMathPreviewCandidateRanges("))
        XCTAssertTrue(source.contains("activeMathPreviewCandidateRanges: activeMathPreviewCandidateRanges"))

        // The windowed scan that backs both the preview-candidate ranges and the
        // active/concealed toggle detection lives in the colocated helper file.
        let toggleSource = try String(
            contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextViewContainer+ActiveMathToggle.swift",
            encoding: .utf8
        )
        XCTAssertTrue(toggleSource.contains("let lowerBound = activeRanges.map(\\.location).min()"))
        XCTAssertTrue(toggleSource.contains("let upperBound = activeRanges.map(NSMaxRange).max()"))
        XCTAssertTrue(toggleSource.contains("if block.sourceRange.location > upperBound { break }"))
    }

    func testActiveMathPreviewInvalidationScansOnlyFenceNeighborhoodForPanel() throws {
        let source = try String(
            contentsOfFile: "Sources/HiMarkdown/Editor/MarkdownTextView+MathPreviewInvalidation.swift",
            encoding: .utf8
        )
        let layoutStart = try XCTUnwrap(source.range(of: "private func activeMathPreviewInvalidationLayout"))
        let layoutBody = source[layoutStart.lowerBound...]

        XCTAssertTrue(layoutBody.contains("codeBlockPanels(in: closingFenceRect)"))
        XCTAssertFalse(layoutBody.contains("codeBlockPanels().first"))
    }

    @MainActor
    func testActiveMathPreviewInvalidationCoversSourcePanel() throws {
        let source = """
        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        let ns = source as NSString
        let body = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)

        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        container.textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        container.textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: body.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let panel = try XCTUnwrap(container.textView.codeBlockPanels().first?.rect)
        let invalidation = try XCTUnwrap(
            container.textView.activeMathPreviewInvalidationRect(forCharacterRange: closingFence)
        )

        XCTAssertTrue(
            invalidation.contains(panel.insetBy(dx: 1, dy: 1)),
            "leaving active display math must repaint the old source panel as well as the rendered preview; otherwise stale panel pixels can stack with the concealed equation"
        )
    }

    @MainActor
    func testActiveMathPreviewInvalidationFoundFromNonAdjacentRange() throws {
        // The doubled-math seam: a selection-only re-render whose apply range does
        // NOT contain the preview's carrier must still invalidate the preview's
        // full painted region, or its old pixels stay on screen under the new
        // concealed glyph. Production passes the active math block range as a
        // candidate so even a range far from the math block finds it without
        // scanning the whole storage.
        let source = "Intro line one.\n\nIntro line two.\n\n$$\n\\frac{1}{2}+\\frac{3}{4}\n$$"
        let ns = source as NSString
        let body = ns.range(of: "\\frac")
        let mathBlock = ns.range(of: "$$\n\\frac{1}{2}+\\frac{3}{4}\n$$")

        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        container.textView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.textView.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        container.updateText(source)
        // Activate the display math so its preview is installed/painted.
        container.textView.setSelectedRange(NSRange(location: body.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        // A narrow range on the very first line — nowhere near the math carrier.
        let firstLine = NSRange(location: 0, length: 3)
        let invalidation = container.textView.activeMathPreviewInvalidationRect(
            forCharacterRange: firstLine,
            candidatePreviewRanges: [mathBlock]
        )
        XCTAssertNotNil(invalidation, "the active preview must be found for invalidation even from a non-adjacent apply range")
    }

    @MainActor
    func testClickingRenderedDisplayMathThenPreviousParagraphKeepsSingleConcealedPreview() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let inlineSentence = ns.range(of: "display block")
        let closingFence = ns.range(of: "$$", options: .backwards)

        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        container.textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        container.textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)

        let renderedRect = try XCTUnwrap(container.textView.blockImageGlyphDrawRects().first?.rect)
        let renderedPoint = NSPoint(x: renderedRect.midX, y: renderedRect.midY)
        XCTAssertTrue(container.textView.handleBlockImageGlyphClick(at: renderedPoint))
        container.applyMarkdownRendering(preservingSelection: true)
        var storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertNotNil(storage.attribute(.hiMarkdownMathPreview, at: closingFence.location, effectiveRange: nil))

        container.textView.setSelectedRange(NSRange(location: inlineSentence.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        storage = try XCTUnwrap(container.textView.textStorage)

        XCTAssertNil(storage.attribute(.hiMarkdownMathPreview, at: closingFence.location, effectiveRange: nil))
        XCTAssertEqual(container.textView.blockImageGlyphDrawRects().count, 1)
    }

    @MainActor
    func testCaretAtMathBlockUpperBoundRegistersAsToggle() throws {
        // Regression for the math "double render" ghost. The renderer's
        // `isRangeActive` is half-open: a caret exactly at a display-math block's
        // upper bound is INACTIVE, so the render swaps the live preview for the
        // concealed equation image. The active-math toggle detector must agree, or
        // that swap fires no full repaint and the old preview stays painted beside
        // the new image. Before the fix, `touchesCaret` counted the upper-bound
        // caret as active, so this transition was (wrongly) reported as "no toggle".
        let source = "Intro.\n\n$$\n\\frac{1}{2}\n$$\n\nAfter."
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17, lineHeightMultiple: 1.18, palette: ThemePalette(theme: .daylight))
        container.updateText(source)
        let document = MarkdownParser().parse(source)
        let mathBlock = try XCTUnwrap(document.blocks.first { $0.kind == .mathBlock })

        func snapshot(caret: Int) -> RenderSnapshot {
            RenderSnapshot(
                text: source, width: 560, activeRanges: [NSRange(location: caret, length: 0)],
                imageBaseURL: nil, renderSettings: container.renderSettings,
                sourceCodeMode: false, focusMode: false, activeLineHighlight: false)
        }
        let inside = snapshot(caret: mathBlock.sourceRange.location + 1)
        let atUpperBound = snapshot(caret: NSMaxRange(mathBlock.sourceRange))

        XCTAssertTrue(
            container.activeMathSetDidToggle(
                previousSnapshot: inside, snapshot: atUpperBound,
                document: document, sourceOrderedBlocks: document.blocks),
            "caret leaving the math body to its upper bound must register as a toggle")
        XCTAssertFalse(
            container.activeMathSetDidToggle(
                previousSnapshot: inside,
                snapshot: snapshot(caret: mathBlock.sourceRange.location + 2),
                document: document, sourceOrderedBlocks: document.blocks),
            "caret staying inside the math body is not a toggle")
    }
}

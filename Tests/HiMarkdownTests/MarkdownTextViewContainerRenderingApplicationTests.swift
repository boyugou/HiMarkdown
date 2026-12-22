import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewContainerRenderingApplicationTests: XCTestCase {
    @MainActor
    func testSelectionChangeInNonMathDocumentDoesNotSynchronouslyScanAndRender() throws {
        let source = (1...500).map { index in
            "## Section \(index)\n\nA regular paragraph with **markdown** content \(index)."
        }.joined(separator: "\n\n")
        var scheduledRenderCount = 0
        let scheduler = RenderScheduler { _ in scheduledRenderCount += 1 }
        let container = MarkdownTextViewContainer(
            frame: NSRect(x: 0, y: 0, width: 1400, height: 700),
            renderScheduler: scheduler
        )
        container.updateText(source)

        let ns = source as NSString
        let initialLocation = ns.range(of: "Section 1").location
        let nextLocation = ns.range(of: "Section 400").location
        container.textView.setSelectedRange(NSRange(location: initialLocation, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertFalse(container.lastRenderedContainsMathBlock)

        let storage = try XCTUnwrap(container.textView.textStorage)
        let staleKey = NSAttributedString.Key("HiMarkdownNoSyncSelectionRenderTest")
        storage.addAttribute(staleKey, value: true, range: NSRange(location: initialLocation, length: 1))
        scheduledRenderCount = 0

        container.textView.setSelectedRange(NSRange(location: nextLocation, length: 0))

        XCTAssertEqual(scheduledRenderCount, 1)
        XCTAssertEqual(
            storage.attribute(staleKey, at: initialLocation, effectiveRange: nil) as? Bool,
            true,
            "plain-document selection changes should be debounced instead of forcing an immediate render"
        )
    }

    @MainActor
    func testSourceModeSelectionChangeDoesNotRebuildPlainStorage() throws {
        let source = (1...500).map { index in
            "## Section \(index)\n\nA regular paragraph with **markdown** content \(index)."
        }.joined(separator: "\n\n")
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.sourceCodeMode = true
        container.updateText(source)

        let ns = source as NSString
        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Section 1").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let snapshotBeforeMove = container.lastRenderedSnapshot
        let sentinelKey = NSAttributedString.Key("HiMarkdownSourceModeNoSelectionRenderTest")
        container.textView.textStorage?.addAttribute(sentinelKey, value: true, range: NSRange(location: 0, length: 1))

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Section 400").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.lastRenderedSnapshot, snapshotBeforeMove)
        XCTAssertEqual(
            container.textView.textStorage?.attribute(sentinelKey, at: 0, effectiveRange: nil) as? Bool,
            true,
            "source mode rendering ignores active ranges; caret moves should not rebuild the full plain attributed string"
        )
    }

    @MainActor
    func testLeavingDisplayMathRendersImmediatelyInsteadOfDebouncingSelectionChange() throws {
        let baseSource = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let source = baseSource + "\n" + (1...20).map { "Tail paragraph \($0)." }.joined(separator: "\n")
        var scheduledRenderCount = 0
        let scheduler = RenderScheduler { _ in scheduledRenderCount += 1 }
        let container = MarkdownTextViewContainer(
            frame: NSRect(x: 0, y: 0, width: 1400, height: 700),
            renderScheduler: scheduler
        )
        container.updateText(source)

        let ns = source as NSString
        let bodyRange = ns.range(of: "\\int")
        container.textView.setSelectedRange(NSRange(location: bodyRange.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        ], range: bodyRange)
        scheduledRenderCount = 0

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Blockquote").location, length: 0))

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(scheduledRenderCount, 0, "leaving display math should not wait for the debounced scheduler")
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertNotNil(storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil))
    }

    @MainActor
    func testEnteringDisplayMathOverwritesStalePurpleSourceAttributes() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Next
        """
        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        let container = MarkdownTextViewContainer(
            frame: NSRect(x: 0, y: 0, width: 1400, height: 700)
        )
        container.renderSettings = settings
        container.updateText(source)

        let ns = source as NSString
        let bodyRange = ns.range(of: "\\int")
        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Next").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular),
            .spellingState: 1
        ], range: bodyRange)

        container.textView.setSelectedRange(NSRange(location: bodyRange.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            settings.palette.color(.mathSource),
            "entering display math must repaint stale syntax colors to the active source color"
        )
        XCTAssertNotEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.systemPurple
        )
        XCTAssertEqual(
            storage.attribute(.spellingState, at: bodyRange.location, effectiveRange: nil) as? Int,
            0,
            "TeX source should stay out of AppKit spell-check underlines while editing"
        )
        XCTAssertNotNil(storage.attribute(.hiMarkdownCodeBlock, at: bodyRange.location, effectiveRange: nil))
    }

    @MainActor
    func testRefreshMathPreviewCommandForcesFullRenderPass() throws {
        let source = """
        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """
        var scheduledRenderCount = 0
        let scheduler = RenderScheduler { render in
            scheduledRenderCount += 1
            render()
        }
        let container = MarkdownTextViewContainer(
            frame: NSRect(x: 0, y: 0, width: 900, height: 500),
            renderScheduler: scheduler
        )
        container.updateText(source)

        let bodyRange = (source as NSString).range(of: "\\int")
        container.textView.setSelectedRange(NSRange(location: bodyRange.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let staleKey = NSAttributedString.Key("HiMarkdownStaleMathPreviewTest")
        container.textView.textStorage?.addAttribute(staleKey, value: true, range: bodyRange)
        scheduledRenderCount = 0

        NotificationCenter.default.post(name: .refreshHiMarkdownRenderedPreviews, object: nil)

        XCTAssertEqual(scheduledRenderCount, 1)
        XCTAssertNil(
            container.textView.textStorage?.attribute(staleKey, at: bodyRange.location, effectiveRange: nil),
            "manual preview refresh should invalidate the previous render snapshot and repaint math attributes even when the text and selection are unchanged"
        )
        XCTAssertNotNil(container.textView.textStorage?.attribute(
            .hiMarkdownMathPreview,
            at: (source as NSString).range(of: "$$", options: .backwards).location,
            effectiveRange: nil
        ))
    }

    @MainActor
    func testRenderingAppliesOnlyPendingEditAttributesWhenSafe() {
        let container = MarkdownTextViewContainer()
        // Blank-line separated: the edited line is its own paragraph
        // run, so the delimiter-bearing run expansion stays on that
        // line and the partial-application machinery is exercised.
        container.updateText("Alpha\n\n**Beta**\n\nGamma\n")
        container.textView.setSelectedRange(NSRange(location: 9, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        // An INTERIOR edit (not touching the ** delimiters): an edit whose
        // boundary lands against a delimiter legitimately takes the full
        // path now (cross-line re-pairing), which would not exercise the
        // partial-application machinery this test pins.
        let interior = (container.textView.string as NSString).range(of: "et")
        container.textView.textStorage?.replaceCharacters(in: interior, with: "ett")
        container.textView.setSelectedRange(NSRange(location: interior.location + 3, length: 0))
        container.recordPendingSourceEdit(affectedRange: interior)

        let testKey = NSAttributedString.Key("HiMarkdownPartialRenderTest")
        container.textView.textStorage?.addAttribute(testKey, value: "outside", range: NSRange(location: 0, length: 1))
        container.textView.textStorage?.addAttribute(testKey, value: "inside", range: NSRange(location: 7, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Alpha\n\n**Betta**\n\nGamma\n")
        XCTAssertEqual(
            container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil) as? String,
            "outside"
        )
        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 7, effectiveRange: nil))
    }

    @MainActor
    func testRenderingKeepsPartialApplicationWhenUnchangedSelectionIsOutsidePendingEdit() {
        let container = MarkdownTextViewContainer()
        // Blank-line separated: the edited line is its own paragraph
        // run, so the delimiter-bearing run expansion stays on that
        // line and the partial-application machinery is exercised.
        container.updateText("Alpha\n\n**Beta**\n\nGamma\n")
        container.textView.setSelectedRange(NSRange(location: 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let interior = (container.textView.string as NSString).range(of: "et")
        container.textView.textStorage?.replaceCharacters(in: interior, with: "ett")
        container.textView.setSelectedRange(NSRange(location: 1, length: 0))
        container.recordPendingSourceEdit(affectedRange: interior)

        let testKey = NSAttributedString.Key("HiMarkdownPartialRenderTest")
        container.textView.textStorage?.addAttribute(testKey, value: "outside", range: NSRange(location: 0, length: 1))
        container.textView.textStorage?.addAttribute(testKey, value: "inside", range: NSRange(location: 7, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Alpha\n\n**Betta**\n\nGamma\n")
        XCTAssertEqual(
            container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil) as? String,
            "outside"
        )
        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 7, effectiveRange: nil))
    }

    @MainActor
    func testRenderingAlsoUpdatesChangedSelectionParagraphsNearPendingEdit() {
        let container = MarkdownTextViewContainer()
        // Blank-line separated: the edited line is its own paragraph
        // run, so the delimiter-bearing run expansion stays on that
        // line and the partial-application machinery is exercised.
        container.updateText("Alpha\n\n**Beta**\n\nGamma\n")
        container.textView.setSelectedRange(NSRange(location: 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let betaRange = (container.textView.string as NSString).range(of: "Beta")
        container.textView.textStorage?.replaceCharacters(in: betaRange, with: "Better")
        container.textView.setSelectedRange(NSRange(location: 19, length: 0))
        container.recordPendingSourceEdit(affectedRange: NSRange(location: betaRange.location, length: 4))

        let testKey = NSAttributedString.Key("HiMarkdownPartialRenderTest")
        container.textView.textStorage?.addAttribute(testKey, value: "outside", range: NSRange(location: 0, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil))
    }

    @MainActor
    func testTextEditRenderReconconcealsPreviousActiveDisplayMathBlock() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote

        Tail paragraph 1.
        Tail paragraph 2.
        Tail paragraph 3.
        Tail paragraph 4.
        Tail paragraph 5.
        Tail paragraph 6.
        Tail paragraph 7.
        Tail paragraph 8.
        Tail paragraph 9.
        Tail paragraph 10.
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        let bodyRange = ns.range(of: "\\int")
        container.textView.setSelectedRange(NSRange(location: bodyRange.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let headingRange = ns.range(of: "Blockquote")
        container.textView.textStorage?.replaceCharacters(
            in: NSRange(location: headingRange.upperBound, length: 0),
            with: "!"
        )
        container.textView.setSelectedRange(NSRange(location: headingRange.upperBound + 1, length: 0))
        container.recordPendingSourceEdit(affectedRange: NSRange(location: headingRange.upperBound, length: 0))

        container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear,
            "a text edit outside display math must still re-conceal the previously active math source"
        )
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "the previous active math block should rebuild its rendered equation carrier during text-edit partial renders"
        )
    }

    @MainActor
    func testTextEditRenderReconcealsInlineEmphasisMarkupInPreviousActiveParagraph() throws {
        let body = (1...12).map { "Tail paragraph \($0) with enough words to span the line." }.joined(separator: "\n\n")
        let source = """
        # Title

        A paragraph with **emphasis** markup that re-conceals once the caret leaves it.

        ## Far Section

        \(body)
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        // Caret inside the emphasis content reveals its `**` delimiters.
        let markupStart = ns.range(of: "**emphasis**").location
        container.textView.setSelectedRange(NSRange(location: markupStart + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertNotEqual(
            storage.attribute(.foregroundColor, at: markupStart, effectiveRange: nil) as? NSColor,
            NSColor.clear,
            "caret inside the emphasis should reveal its `**` markup"
        )

        // A text edit in a far paragraph moves the caret away. The previously
        // active emphasis paragraph must be restyled in the same partial render so
        // its `**` re-conceals, instead of being left as visible raw markup.
        let farRange = ns.range(of: "Tail paragraph 1")
        container.textView.textStorage?.replaceCharacters(
            in: NSRange(location: farRange.location, length: 0),
            with: "!"
        )
        container.textView.setSelectedRange(NSRange(location: farRange.location + 1, length: 0))
        container.recordPendingSourceEdit(affectedRange: NSRange(location: farRange.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: markupStart, effectiveRange: nil) as? NSColor,
            NSColor.clear,
            "a text edit elsewhere must re-conceal the `**` left revealed at the previous caret"
        )
    }

    @MainActor
    func testTextEditRestrictedRangeIncludesPreviousActiveDisplayMathBlock() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote

        Tail paragraph 1.
        Tail paragraph 2.
        Tail paragraph 3.
        Tail paragraph 4.
        Tail paragraph 5.
        Tail paragraph 6.
        Tail paragraph 7.
        Tail paragraph 8.
        Tail paragraph 9.
        Tail paragraph 10.
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)
        let document = MarkdownAttributeRenderer().parse(source)
        container.lastRenderedDocument = document
        container.lastRenderedTextVersion = container.textVersion

        let bodyRange = ns.range(of: "\\int")
        let headingRange = ns.range(of: "Blockquote")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: headingRange.upperBound, length: 0))

        let previousSnapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: bodyRange.location + 3, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )
        let snapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: headingRange.upperBound, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )

        let windows = try XCTUnwrap(container.partialRenderWindows(
            previousSnapshot: previousSnapshot,
            snapshot: snapshot
        ))
        XCTAssertTrue(
            windows.contains { NSIntersectionRange($0, bodyRange).length > 0 },
            "text-edit partial renders must restyle the previously active math body, not only the edit and current caret paragraphs"
        )
    }

    @MainActor
    func testSelectionOnlyRenderAppliesOnlyOldAndNewActiveParagraphs() {
        let container = MarkdownTextViewContainer()
        // Blank-line separated: the edited line is its own paragraph
        // run, so the delimiter-bearing run expansion stays on that
        // line and the partial-application machinery is exercised.
        container.updateText("Alpha\n\n**Beta**\n\nGamma\n")
        container.textView.setSelectedRange(NSRange(location: 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.setSelectedRange(NSRange(location: 10, length: 0))
        let testKey = NSAttributedString.Key("HiMarkdownPartialRenderTest")
        container.textView.textStorage?.addAttribute(
            testKey,
            value: "old-active",
            range: NSRange(location: 0, length: 1)
        )
        container.textView.textStorage?.addAttribute(
            testKey,
            value: "new-active",
            range: NSRange(location: 6, length: 1)
        )
        container.textView.textStorage?.addAttribute(testKey, value: "outside", range: NSRange(location: 17, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil))
        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 7, effectiveRange: nil))
        XCTAssertEqual(
            container.textView.textStorage?.attribute(testKey, at: 17, effectiveRange: nil) as? String,
            "outside"
        )
    }

    @MainActor
    func testFocusModeSelectionOnlyRenderAppliesOnlyOldAndNewActiveParagraphs() {
        let container = MarkdownTextViewContainer()
        container.focusMode = true
        container.updateText("Alpha\n\nBeta\n\nGamma\n")
        container.textView.setSelectedRange(NSRange(location: 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let testKey = NSAttributedString.Key("HiMarkdownFocusPartialRenderTest")
        let source = container.textView.string as NSString
        let betaLocation = source.range(of: "Beta").location
        let gammaLocation = source.range(of: "Gamma").location
        container.textView.textStorage?.addAttribute(
            testKey,
            value: "outside",
            range: NSRange(location: gammaLocation, length: 1)
        )

        container.textView.setSelectedRange(NSRange(location: betaLocation, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(
            container.textView.textStorage?.attribute(testKey, at: gammaLocation, effectiveRange: nil) as? String,
            "outside",
            "focus-mode caret moves should use selection-only partial application; a full storage replacement would clear this untouched paragraph"
        )
    }

    @MainActor
    func testSelectionOnlyRenderReconconcealsWholeDisplayMathBlockWhenLeavingFence() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.updateText(source)

        let bodyStart = ns.range(of: "\\int").location
        let closingFence = ns.range(
            of: "$$",
            options: [],
            range: NSRange(location: bodyStart, length: ns.length - bodyStart)
        )
        container.textView.setSelectedRange(NSRange(location: closingFence.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let bodyRange = ns.range(of: "\\int")
        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        ], range: bodyRange)

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Blockquote").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let color = try XCTUnwrap(container.textView.textStorage?.attribute(
            .foregroundColor,
            at: bodyRange.location,
            effectiveRange: nil
        ) as? NSColor)
        XCTAssertEqual(
            color,
            NSColor.clear,
            "leaving a display-math fence must reapply concealment to the whole math body, not only the fence paragraph"
        )
    }

    @MainActor
    func testSelectionOnlyRenderReconconcealsWholeDisplayMathBlockWhenLeavingBody() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        let bodyRange = ns.range(of: "\\int")
        container.textView.setSelectedRange(NSRange(location: bodyRange.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        ], range: bodyRange)

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Blockquote").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let color = try XCTUnwrap(container.textView.textStorage?.attribute(
            .foregroundColor,
            at: bodyRange.location,
            effectiveRange: nil
        ) as? NSColor)
        XCTAssertEqual(
            color,
            NSColor.clear,
            "leaving a display-math body must reapply concealment to the whole math body, not leave stale source styling"
        )
        XCTAssertNotNil(
            container.textView.textStorage?.attribute(
                .hiMarkdownBlockImageGlyph,
                at: bodyRange.location,
                effectiveRange: nil
            ),
            "leaving the body should rebuild the rendered equation carrier"
        )
    }

    @MainActor
    func testSelectionChangeAutomaticallyReconcealsDisplayMathBlockWhenLeavingBody() async throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        let bodyRange = ns.range(of: "\\int")
        container.textView.setSelectedRange(NSRange(location: bodyRange.location + 3, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        ], range: bodyRange)

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Blockquote").location, length: 0))
        try await Task.sleep(nanoseconds: 50_000_000)

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear,
            "moving the caret out of display math should schedule a render and hide stale TeX source"
        )
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "moving the caret out of display math should rebuild the rendered equation carrier"
        )
    }

    @MainActor
    func testSelectionOnlyRenderUsesCurrentParseWhenCachedDocumentMissesMathBlock() throws {
        let baseSource = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let source = baseSource + "\n" + (1...20).map { "Tail paragraph \($0)." }.joined(separator: "\n")
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.updateText(source)

        // Simulate the real stale-cache edge: the previous snapshot says the
        // caret was inside a math body, but the cached parsed document has not
        // yet caught the newly formed math block. The current parse must still
        // expand the render/apply range to the entire construct.
        container.lastRenderedDocument = MarkdownAttributeRenderer().parse("plain text")
        container.lastRenderedReparseBlocks = []
        container.lastRenderedTextVersion = container.textVersion

        let renderer = MarkdownAttributeRenderer(
            settings: container.renderSettings,
            syntaxOptions: container.syntaxOptions
        )
        let document = renderer.parse(source)
        let bodyRange = ns.range(of: "\\int")
        let headingRange = ns.range(of: "Blockquote")
        let previousSnapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: bodyRange.location + 3, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )
        let snapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: headingRange.location, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )

        let windows = try XCTUnwrap(container.partialRenderWindows(
            previousSnapshot: previousSnapshot,
            snapshot: snapshot,
            expansionDocument: document
        ))
        let restricted = try XCTUnwrap(
            windows
                .first { $0.location <= bodyRange.location && NSMaxRange($0) >= NSMaxRange(bodyRange) }
        )
        XCTAssertTrue(
            restricted.location <= bodyRange.location && NSMaxRange(restricted) >= NSMaxRange(bodyRange),
            "current parse must expand stale-cache selection renders over the whole display-math construct"
        )

        let rendered = renderer.render(
            document: document,
            width: container.bounds.width,
            activeRanges: snapshot.activeRanges,
            restrictedTo: restricted
        )
        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        ], range: bodyRange)

        container.applyRenderedTextStorage(
            rendered,
            window: restricted,
            snapshot: snapshot,
            previousSnapshot: previousSnapshot,
            expansionDocument: document
        )

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "leaving math with a stale cached document should still replace the source with a rendered equation"
        )
    }

    @MainActor
    func testSelectionOnlyEnteringDisplayMathRestylesClosingFenceTerminator() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        let renderer = MarkdownAttributeRenderer(
            settings: container.renderSettings,
            syntaxOptions: container.syntaxOptions
        )
        let document = renderer.parse(source)
        let headingRange = ns.range(of: "Blockquote")
        let bodyRange = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)

        container.lastRenderedDocument = document
        container.lastRenderedReparseBlocks = []
        container.lastRenderedNestedEmphasisSpans = []
        container.lastRenderedNestedLinkSpans = []
        container.lastRenderedTextVersion = container.textVersion
        container.lastRenderedSnapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: headingRange.location, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )

        container.textView.textStorage?.addAttribute(
            .paragraphStyle,
            value: NSMutableParagraphStyle(),
            range: NSRange(location: NSMaxRange(closingFence), length: 1)
        )

        container.textView.setSelectedRange(NSRange(location: bodyRange.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(container.textView.textStorage)
        let closingTerminatorStyle = try XCTUnwrap(
            storage.attribute(.paragraphStyle, at: NSMaxRange(closingFence), effectiveRange: nil) as? NSParagraphStyle
        )
        XCTAssertEqual(
            closingTerminatorStyle.firstLineHeadIndent,
            MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
        )
        XCTAssertEqual(closingTerminatorStyle.headIndent, MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
    }

    @MainActor
    func testSelectionOnlyEnteringDisplayMathKeepsClosingFenceInsideSourcePanel() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)

        let headingRange = ns.range(of: "Blockquote")
        textView.setSelectedRange(NSRange(location: headingRange.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let bodyRange = ns.range(of: "\\int")
        let openingFence = ns.range(of: "$$")
        let closingFence = ns.range(of: "$$", options: .backwards)
        textView.setSelectedRange(NSRange(location: bodyRange.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingRect = try glyphVisualRect(for: openingFence, in: textView)
        let bodyRect = try glyphVisualRect(for: bodyRange, in: textView)
        let closingRect = try glyphVisualRect(for: closingFence, in: textView)

        XCTAssertTrue(panel.contains(openingRect), "the opening $$ should sit inside the active math source panel")
        XCTAssertTrue(
            panel.contains(bodyRect),
            "the editable math source should sit inside the active math source panel"
        )
        XCTAssertTrue(
            panel.contains(closingRect),
            "the closing $$ should not hang outside the active math source panel"
        )
        XCTAssertEqual(openingRect.minX, closingRect.minX, accuracy: 0.5)
        XCTAssertEqual(bodyRect.minX, closingRect.minX, accuracy: 0.5)
    }

    @MainActor
    func testTextEditInsideDisplayMathKeepsClosingFenceInsideSourcePanel() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1_450, height: 900))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 1_450, height: 900)
        textView.textContainer?.size = NSSize(width: 1_360, height: 1_000_000)
        container.updateText(source)

        let bodyRange = ns.range(of: "\\int")
        textView.setSelectedRange(NSRange(location: bodyRange.location + 7, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let editRange = NSRange(location: bodyRange.location + 7, length: 0)
        textView.textStorage?.replaceCharacters(in: editRange, with: " ")
        textView.setSelectedRange(NSRange(location: editRange.location + 1, length: 0))
        container.recordPendingSourceEdit(affectedRange: editRange)
        container.applyMarkdownRendering(preservingSelection: true)

        let edited = textView.string as NSString
        let openingFence = edited.range(of: "$$")
        let editedBody = edited.range(of: "\\int")
        let closingFence = edited.range(of: "$$", options: .backwards)
        let panel = try XCTUnwrap(textView.codeBlockPanels().first?.rect)
        let openingRect = try glyphVisualRect(for: openingFence, in: textView)
        let bodyRect = try glyphVisualRect(for: editedBody, in: textView)
        let closingRect = try glyphVisualRect(for: closingFence, in: textView)

        XCTAssertTrue(
            panel.contains(openingRect),
            "editing math source should keep the opening $$ inside the active panel"
        )
        XCTAssertTrue(
            panel.contains(bodyRect),
            "editing math source should keep the changed formula line inside the active panel"
        )
        XCTAssertTrue(
            panel.contains(closingRect),
            "editing math source should keep the closing $$ inside the active panel"
        )
        XCTAssertEqual(openingRect.minX, closingRect.minX, accuracy: 0.5)
        XCTAssertEqual(bodyRect.minX, closingRect.minX, accuracy: 0.5)
    }

    @MainActor
    func testSelectionOnlyMathExpansionIncludesClosingFenceParagraphTerminator() throws {
        let baseSource = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let source = baseSource + "\n" + (1...20).map { "Tail paragraph \($0)." }.joined(separator: "\n")
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        let renderer = MarkdownAttributeRenderer(
            settings: container.renderSettings,
            syntaxOptions: container.syntaxOptions
        )
        let document = renderer.parse(source)
        let headingRange = ns.range(of: "Blockquote")
        let bodyRange = ns.range(of: "\\int")
        let closingFence = ns.range(of: "$$", options: .backwards)
        let closingParagraph = ns.paragraphRange(for: closingFence)
        let previousSnapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: headingRange.location, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )
        let snapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: bodyRange.location + 7, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )

        let windows = try XCTUnwrap(container.partialRenderWindows(
            previousSnapshot: previousSnapshot,
            snapshot: snapshot,
            expansionDocument: document
        ))

        XCTAssertTrue(
            windows
                .contains { $0.location <= closingParagraph.location && NSMaxRange($0) >= NSMaxRange(closingParagraph)
                },
            "the window must reach the closing fence's terminator"
        )
    }

    @MainActor
    func testSelectionOnlyApplyRefreshesStaleCachedDocumentBeforeLeavingDisplayMath() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 1400, height: 700))
        container.updateText(source)

        let bodyRange = ns.range(of: "\\int")
        let headingRange = ns.range(of: "Blockquote")
        let staleDocument = ParsedMarkdown(
            source: source,
            blocks: [
                MarkdownBlock(
                    kind: .paragraph,
                    sourceRange: NSRange(location: 0, length: ns.length),
                    markupRange: nil,
                    contentRange: NSRange(location: 0, length: ns.length)
                )
            ],
            spans: []
        )
        container.lastRenderedDocument = staleDocument
        container.lastRenderedReparseBlocks = []
        container.lastRenderedNestedEmphasisSpans = []
        container.lastRenderedNestedLinkSpans = []
        container.lastRenderedTextVersion = container.textVersion
        container.lastRenderedSnapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: bodyRange.location + 3, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )

        container.textView.textStorage?.addAttributes([
            .foregroundColor: NSColor.systemPurple,
            .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        ], range: bodyRange)
        container.textView.needsDisplay = false

        container.textView.setSelectedRange(NSRange(location: headingRange.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear,
            "selection-only apply must not trust a stale cached parse that misses the display-math construct"
        )
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "leaving display math should rebuild the rendered equation even when the previous parse cache missed it"
        )
        XCTAssertTrue(
            container.textView.invalidateRenderedGlyphOverlays(intersectingCharacterRange: bodyRange),
            "selection-only math re-concealment must leave a detectable rendered glyph overlay for explicit redraw"
        )
    }

    @MainActor
    func testSelectionOnlyRenderKeepsTableGridGlyphRegardlessOfCaret() throws {
        // Frozen-presentation: the table is always a grid, whether the caret is
        // in a data row or outside the table. A selection-only (partial) render
        // must keep the carrier glyph installed in both states rather than
        // dropping it when the caret lands inside.
        let source = """
        Before

        | Name | Value |
        | --- | ---: |
        | Alpha | 1 |
        | Beta | 2 |

        After
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.updateText(source)
        let headerStart = ns.range(of: "| Name").location

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Beta").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNotNil(
            container.textView.textStorage?.attribute(.hiMarkdownBlockImageGlyph, at: headerStart, effectiveRange: nil),
            "a caret inside a data row keeps the grid frozen — the carrier glyph stays installed"
        )

        container.textView.setSelectedRange(NSRange(location: ns.range(of: "After").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNotNil(
            container.textView.textStorage?.attribute(.hiMarkdownBlockImageGlyph, at: headerStart, effectiveRange: nil),
            "moving the caret out keeps the table carrier glyph installed"
        )
    }

    @MainActor
    func testSelectionOnlyTableExpansionUsesCurrentParsedDocument() throws {
        let source = """
        Before

        | Name | Value |
        | --- | ---: |
        | Alpha | 1 |
        | Beta | 2 |

        After
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.updateText(source)
        container.lastRenderedDocument = MarkdownAttributeRenderer().parse("Before\n\nAfter")
        container.lastRenderedTextVersion = container.textVersion

        let document = MarkdownAttributeRenderer().parse(source)
        let active = NSRange(location: ns.range(of: "Beta").location, length: 0)
        let expanded = container.renderExpansionRange(
            for: active,
            source: ns,
            fullRange: NSRange(location: 0, length: ns.length),
            document: document
        )

        let header = ns.range(of: "| Name")
        let lastRow = ns.range(of: "| Beta")
        XCTAssertLessThanOrEqual(expanded.location, header.location)
        XCTAssertGreaterThanOrEqual(NSMaxRange(expanded), NSMaxRange(lastRow))
    }

    @MainActor
    func testSelectionOnlyApplicationRebuildsMermaidCarrierWhenLeavingLaterLine() throws {
        let source = """
        Before

        ```mermaid
        graph TD
        A-->B
        ```

        After
        """
        let ns = source as NSString
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.updateText(source)

        let bodyLine = ns.range(of: "A-->B")
        container.textView.setSelectedRange(NSRange(location: bodyLine.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let renderer = MarkdownAttributeRenderer(
            settings: container.renderSettings,
            syntaxOptions: container.syntaxOptions
        )
        let document = renderer.parse(source)
        container.lastRenderedDocument = document
        container.lastRenderedReparseBlocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        let rendered = renderer.render(
            document: document,
            width: container.bounds.width,
            activeRanges: [NSRange(location: ns.range(of: "After").location, length: 0)],
            mermaidImageProvider: { _ in Self.stubBlockImage() }
        )
        let previousSnapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: bodyLine.location, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )
        let snapshot = RenderSnapshot(
            text: source,
            width: container.bounds.width,
            activeRanges: [NSRange(location: ns.range(of: "After").location, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )
        container.lastRenderedTextVersion = container.textVersion

        let carrier = ns.range(of: "graph TD").location
        XCTAssertNil(container.textView.textStorage?.attribute(
            .hiMarkdownBlockImageGlyph,
            at: carrier,
            effectiveRange: nil
        ))

        container.applyRenderedTextStorage(rendered, snapshot: snapshot, previousSnapshot: previousSnapshot)

        XCTAssertNotNil(
            container.textView.textStorage?.attribute(.hiMarkdownBlockImageGlyph, at: carrier, effectiveRange: nil),
            "leaving a later Mermaid source line must apply the block-image carrier line, not only the old caret paragraph"
        )
    }

    private static func stubBlockImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 120, height: 80))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 120, height: 80).fill()
        image.unlockFocus()
        return image
    }

    @MainActor
    func testFocusModeUsesFullRenderApplicationDespitePendingEdit() {
        let container = MarkdownTextViewContainer()
        // Blank-line separated: the edited line is its own paragraph
        // run, so the delimiter-bearing run expansion stays on that
        // line and the partial-application machinery is exercised.
        container.updateText("Alpha\n\n**Beta**\n\nGamma\n")
        container.focusMode = true
        container.textView.setSelectedRange(NSRange(location: 9, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        // An INTERIOR edit (not touching the ** delimiters): an edit whose
        // boundary lands against a delimiter legitimately takes the full
        // path now (cross-line re-pairing), which would not exercise the
        // partial-application machinery this test pins.
        let interior = (container.textView.string as NSString).range(of: "et")
        container.textView.textStorage?.replaceCharacters(in: interior, with: "ett")
        container.textView.setSelectedRange(NSRange(location: interior.location + 3, length: 0))
        container.recordPendingSourceEdit(affectedRange: interior)

        let testKey = NSAttributedString.Key("HiMarkdownPartialRenderTest")
        container.textView.textStorage?.addAttribute(testKey, value: "outside", range: NSRange(location: 0, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil))
    }

    @MainActor
    func testRenderingRestoresContinuousSpellCheckingAfterFullStorageRefresh() {
        let container = MarkdownTextViewContainer()
        container.textView.isContinuousSpellCheckingEnabled = true
        let source = "Text\n```swift\nlet misspelledIdentifier = true\n```\n"
        let attributed = container.renderer.render(source, width: 700, activeRanges: [])
        let snapshot = RenderSnapshot(
            text: source,
            width: 700,
            activeRanges: [],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )

        container.applyRenderedTextStorage(attributed, snapshot: snapshot, previousSnapshot: nil)

        XCTAssertTrue(container.textView.isContinuousSpellCheckingEnabled)
        XCTAssertEqual(container.textView.string, source)
    }

    @MainActor
    func testRenderingSkipsWhileInputMethodHasMarkedText() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\n**Beta**")
        container.applyMarkdownRendering(preservingSelection: true)
        let renderedVersion = container.lastRenderedTextVersion

        container.textView.setMarkedText(
            "拼",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 0, length: 0)
        )

        XCTAssertTrue(container.textView.hasMarkedText())

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.lastRenderedTextVersion, renderedVersion)
        XCTAssertNotEqual(container.textVersion, renderedVersion)
        XCTAssertEqual(container.lastRenderedSnapshot?.text, "Alpha\n**Beta**")
    }

    func testPartialRenderExpansionConsumesCachedSourceOrderedBlocks() throws {
        let rendering = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Rendering.swift")
        let application =
            try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderingApplication.swift")
        let expansion = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderExpansion.swift")

        XCTAssertTrue(rendering.contains("expansionBlocks: resolution.reparseBlocks"))
        XCTAssertTrue(rendering.contains("expansionBlocks: renderOutput.reparseBlocks"))
        XCTAssertTrue(application.contains("sourceOrderedBlocks: expansionBlocks"))
        XCTAssertFalse(expansion.contains("blocks.filter(\\.kind.isRenderedTableRow)"))
        XCTAssertFalse(expansion.contains("first(where:"))
        XCTAssertTrue(expansion.contains("if block.sourceRange.location > probeRange.upperBound { break }"))
        XCTAssertTrue(expansion.contains("return currentRunContainsProbe ? currentRun : nil"))
    }

    func testPartialInlineRenderingConsumesCachedSourceOrderedSpans() throws {
        let parseCache = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+ParseCache.swift")
        let parseResolution = try readSourceFile("Sources/MarkdownCore/MarkdownParseResolution.swift")
        let rendering = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Rendering.swift")
        let renderer = try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer.swift")
        let inlineStyles = try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer+InlineStyles.swift")
        let nestedInlineStyles =
            try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer+NestedInlineStyles.swift")
        let imagePreview = try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer+ImagePreview.swift")

        XCTAssertTrue(parseCache.contains("sourceOrderedSpans: cachedSourceOrderedSpans"))
        XCTAssertTrue(parseCache.contains("sourceOrderedNestedEmphasis: cachedSourceOrderedEmphasis"))
        XCTAssertTrue(parseCache.contains("sourceOrderedNestedLinks: cachedSourceOrderedLinks"))
        XCTAssertTrue(parseCache.contains("sourceOrderedLinkedImages: cachedSourceOrderedLinkedImages"))
        XCTAssertTrue(parseResolution.contains("MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)"))
        XCTAssertTrue(parseResolution.contains("MarkdownReparseWindowPlanner.sourceOrderedSpans(nestedEmphasis)"))
        XCTAssertTrue(parseResolution.contains("MarkdownReparseWindowPlanner.sourceOrderedSpans(nestedLinks)"))
        XCTAssertTrue(parseResolution.contains("Self.sourceOrderedLinkedImages(linkedImages)"))
        XCTAssertTrue(rendering.contains("sourceOrderedSpans: resolution.sourceOrderedSpans"))
        XCTAssertTrue(rendering.contains("sourceOrderedNestedEmphasisSpans: resolution.sourceOrderedNestedEmphasis"))
        XCTAssertTrue(rendering.contains("sourceOrderedNestedLinkSpans: resolution.sourceOrderedNestedLinks"))
        XCTAssertTrue(rendering.contains("sourceOrderedLinkedImageSpans: resolution.sourceOrderedLinkedImages"))
        XCTAssertTrue(renderer.contains("sourceOrderedSpans: orderedSpans"))
        XCTAssertTrue(renderer.contains("sourceOrderedPrecomputedSpans: sourceOrderedNestedEmphasisSpans"))
        XCTAssertTrue(renderer.contains("sourceOrderedPrecomputedSpans: sourceOrderedNestedLinkSpans"))
        XCTAssertTrue(renderer.contains("sourceOrderedPrecomputed: sourceOrderedLinkedImageSpans"))
        XCTAssertTrue(inlineStyles.contains("let spansForStyling = restrictedTo == nil"))
        XCTAssertTrue(nestedInlineStyles.contains("let spansForMerging = restrictedTo == nil"))
        XCTAssertTrue(nestedInlineStyles.contains("let linksForStyling = restrictedTo == nil"))
        XCTAssertTrue(inlineStyles.contains("span.sourceRange.location > NSMaxRange(restrictedTo)"))
        XCTAssertTrue(imagePreview.contains("let linkedImagesForRendering = restrictedTo == nil"))
        XCTAssertTrue(imagePreview.contains("linkRange.location > NSMaxRange(restrictedTo)"))
    }

    @MainActor
    func testDirectLastRenderedDocumentAssignmentRefreshesDerivedIndexes() {
        let source = """
        ```swift
        let value = 1
        ```

        $$
        x + y
        $$
        """
        let container = MarkdownTextViewContainer()
        let document = MarkdownAttributeRenderer().parse(source)

        container.lastRenderedDocument = document

        XCTAssertTrue(container.lastRenderedContainsMathBlock)
        XCTAssertTrue(container.lastRenderedContainsFencedCodeBlock)
        XCTAssertNotNil(container.lastRenderedMathRangeIndex)
        XCTAssertNotNil(container.spellCheckLayoutDelegate.exclusionIndex)
    }

    func testRenderCommitReusesCachedSourceOrderedParseState() throws {
        let container = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer.swift")
        let rendering = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Rendering.swift")
        let renderState = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderState.swift")
        let codeIndex = try readSourceFile("Sources/EditorKit/MarkdownCodeRangeIndex.swift")
        let mathIndex = try readSourceFile("Sources/EditorKit/MarkdownMathRangeIndex.swift")

        XCTAssertTrue(rendering.contains("commitRenderedParseState("))
        XCTAssertTrue(rendering.contains("sourceOrderedSpans: renderOutput.sourceOrderedSpans"))
        XCTAssertTrue(container.contains("guard !isCommittingRenderedParseState else { return }"))
        XCTAssertTrue(renderState.contains("sourceOrderedBlocks: sourceOrderedBlocks"))
        XCTAssertTrue(renderState.contains("sourceOrderedSpans: sourceOrderedSpans"))
        XCTAssertTrue(codeIndex.contains("sourceOrderedBlocks: [MarkdownBlock]? = nil"))
        XCTAssertTrue(mathIndex.contains("sourceOrderedSpans: [MarkdownSpan]? = nil"))
    }

    @MainActor
    private func glyphVisualRect(for range: NSRange, in textView: MarkdownTextView) throws -> NSRect {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        XCTAssertNotEqual(glyphRange.location, NSNotFound)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textView.textContainerOrigin.x
        rect.origin.y += textView.textContainerOrigin.y
        return rect
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }
}

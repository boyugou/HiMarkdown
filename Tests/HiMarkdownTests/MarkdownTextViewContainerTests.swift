import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewContainerTests: XCTestCase {
    @MainActor
    func testEmptyEditorShowsPlaceholderWithoutChangingSourceText() {
        let container = MarkdownTextViewContainer()
        container.updateText("")

        XCTAssertEqual(container.textView.string, "")
        XCTAssertEqual(container.textView.placeholderText, "Start writing in Markdown…")
    }

    @MainActor
    func testFirstInWindowRenderIsDeferredAndCapturesRealColumnWidth() {
        // Render offscreen first, as the SwiftUI makeNSView path does before the
        // view is installed and laid out: bounds.width is 0, so this captures a
        // placeholder-width snapshot.
        let container = MarkdownTextViewContainer()
        container.updateText("# Heading\n\nA body paragraph long enough to wrap at a real on-screen column width.")
        XCTAssertEqual(container.bounds.width, 0)
        XCTAssertEqual(container.lastRenderedSnapshot?.width, 120)

        // Install in a real window: the first layout() pass runs at the real
        // width but must DEFER the render to the next runloop turn (the scroll
        // view's clip geometry is not yet reconciled during this pass; rendering
        // synchronously against it leaves the editor blank on open).
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = container
        container.layoutSubtreeIfNeeded()
        XCTAssertEqual(
            container.lastRenderedSnapshot?.width, 120,
            "the first in-window render must be deferred, not run synchronously inside layout()"
        )

        let drained = expectation(description: "deferred first in-window render")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)

        // A diagram finished for any editor in the process discards this
        // editor's snapshot and schedules another render.
        container.asyncRenderedImageDidBecomeAvailable()
        let deadline = Date().addingTimeInterval(5)
        while container.lastRenderedSnapshot == nil, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }

        XCTAssertGreaterThan(container.bounds.width, 0)
        XCTAssertEqual(
            container.lastRenderedSnapshot?.width, container.currentTextColumnWidth(),
            "after the deferred turn the editor must render at its real text column width, not the offscreen placeholder width"
        )
    }

    @MainActor
    func testEmptyEditorPlaceholderUsesThemeSecondaryText() {
        let container = MarkdownTextViewContainer()
        let palette = ThemePalette(theme: .midnight)
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: palette
        )
        container.updateText("")

        XCTAssertEqual(
            container.textView.placeholderDrawingColor,
            palette.color(.secondaryText).withAlphaComponent(0.72)
        )
    }

    @MainActor
    func testActiveMathPreviewSeparatorUsesThemeSecondaryText() {
        let container = MarkdownTextViewContainer()
        let palette = ThemePalette(theme: .midnight)
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: palette
        )

        XCTAssertEqual(
            container.textView.activeMathPreviewSeparatorColor,
            palette.color(.secondaryText).withAlphaComponent(0.18)
        )
    }

    @MainActor
    func testActiveMathPreviewSeparatorAdaptsForLightThemes() {
        let container = MarkdownTextViewContainer()
        let palette = ThemePalette(theme: .daylight)
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: palette
        )

        XCTAssertEqual(
            container.textView.activeMathPreviewSeparatorColor,
            palette.color(.secondaryText).withAlphaComponent(0.22)
        )
    }

    @MainActor
    func testBlockListRuleAndHeadingDividerUseThemeSecondaryText() {
        let container = MarkdownTextViewContainer()
        let palette = ThemePalette(theme: .midnight)
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: palette
        )

        // The thematic-break rule is deliberately stronger (and thicker, drawn
        // elsewhere) than the hairline heading divider so the two read distinctly.
        XCTAssertEqual(container.textView.blockListRuleColor, palette.color(.secondaryText).withAlphaComponent(0.45))
        XCTAssertEqual(container.textView.headingDividerColor, palette.color(.secondaryText).withAlphaComponent(0.22))
    }

    @MainActor
    func testEmptyFencedCodeBlockDrawsNoStrayPanel() {
        // An empty ```/``` pair collapses to its concealed 1pt fence lines; it
        // must not paint a stray thin code panel. A block with content still
        // draws exactly one panel.
        func panelCount(for source: String) -> Int {
            let editor = makeMarkdownTextViewFocusedEditor()
            let textView = editor.container.textView
            textView.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
            textView.textContainer?.size = NSSize(width: 580, height: 1_000_000)
            editor.container.updateText(source)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
            }
            return textView.codeBlockPanels().count
        }

        XCTAssertEqual(panelCount(for: "para\n\n```\n```\n\nx"), 0)
        XCTAssertEqual(panelCount(for: "para\n\n```\ncode\n```\n\nx"), 1)
    }

    @MainActor
    func testCodeBlockPanelsAreOnePerBlock() {
        func panelCount(for source: String) -> Int {
            let editor = makeMarkdownTextViewFocusedEditor()
            let textView = editor.container.textView
            textView.frame = NSRect(x: 0, y: 0, width: 600, height: 800)
            textView.textContainer?.size = NSSize(width: 580, height: 1_000_000)
            editor.container.updateText(source)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
            }
            return textView.codeBlockPanels().count
        }

        // Two back-to-back fenced blocks (no blank line between) must draw two
        // panels, not fuse into one tall panel through their adjacent fences.
        XCTAssertEqual(panelCount(for: "```\nAAA\n```\n```\nBBB\n```"), 2)
        // Consecutive indented-code lines are one panel.
        XCTAssertEqual(panelCount(for: "    line1\n    line2\n    line3"), 1)
        // A single fenced block with internal blank lines stays one panel.
        XCTAssertEqual(panelCount(for: "```\nAAA\n\n\nBBB\n```"), 1)
    }

    @MainActor
    func testAdjacentCodeBlockPanelsDoNotOverlap() {
        func panelRanges(for source: String) -> [(min: CGFloat, max: CGFloat)] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let textView = editor.container.textView
            textView.frame = NSRect(x: 0, y: 0, width: 700, height: 900)
            textView.textContainer?.size = NSSize(width: 680, height: 1_000_000)
            editor.container.updateText(source)
            editor.container.applyMarkdownRendering(preservingSelection: true)
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
            }
            return textView.codeBlockPanels().map { ($0.rect.minY, $0.rect.maxY) }
        }

        // Back-to-back blocks meet flush; padding is clamped so the rounded
        // panels never overlap (which would cross their borders).
        let ranges = panelRanges(for: "```\nA\n```\n```\nB\n```\n```\nC\n```")
        XCTAssertEqual(ranges.count, 3)
        for index in 1..<ranges.count {
            XCTAssertLessThanOrEqual(ranges[index - 1].max, ranges[index].min + 0.01)
        }
    }

    @MainActor
    func testCodePanelDoesNotBleedIntoAdjacentText() {
        // A code block immediately followed by (or following) a paragraph with
        // no blank line between them must not have its padding overlap that
        // paragraph's line.
        func panelAndTextEdges(
            _ source: String,
            marker: String
        ) -> (panelMin: CGFloat, panelMax: CGFloat, textMin: CGFloat, textMax: CGFloat) {
            let editor = makeMarkdownTextViewFocusedEditor()
            let textView = editor.container.textView
            textView.frame = NSRect(x: 0, y: 0, width: 700, height: 900)
            textView.textContainer?.size = NSSize(width: 680, height: 1_000_000)
            editor.container.updateText(source)
            textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
            editor.container.applyMarkdownRendering(preservingSelection: true)
            guard let lm = textView.layoutManager, let tc = textView.textContainer else {
                return (0, 0, 0, 0)
            }
            lm.ensureLayout(for: tc)
            let loc = (source as NSString).range(of: marker).location
            let glyphs = lm.glyphRange(
                forCharacterRange: NSRange(location: loc, length: (marker as NSString).length),
                actualCharacterRange: nil
            )
            var textRect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
            textRect.origin.y += textView.textContainerOrigin.y
            let panels = textView.codeBlockPanels()
            return (
                panels.map(\.rect.minY).min() ?? 0,
                panels.map(\.rect.maxY).max() ?? 0,
                textRect.minY,
                textRect.maxY
            )
        }

        // Paragraph follows the block: its top must be at or below the panel bottom.
        let below = panelAndTextEdges("```\ncode\n```\nAFTER", marker: "AFTER")
        XCTAssertGreaterThanOrEqual(below.textMin, below.panelMax - 0.5)

        // Paragraph precedes the block: its bottom must be at or above the panel top.
        let above = panelAndTextEdges("BEFORE\n```\ncode\n```", marker: "BEFORE")
        XCTAssertLessThanOrEqual(above.textMax, above.panelMin + 0.5)
    }

    @MainActor
    func testEditorUsesNativeSmartInsertDeleteSpacing() {
        let container = MarkdownTextViewContainer()

        XCTAssertTrue(container.textView.smartInsertDeleteEnabled)
    }

    @MainActor
    func testEditorDisablesSourceMutatingTextSubstitutions() {
        let container = MarkdownTextViewContainer()

        XCTAssertFalse(container.textView.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(container.textView.isAutomaticDashSubstitutionEnabled)
        XCTAssertFalse(container.textView.isAutomaticTextReplacementEnabled)
        XCTAssertFalse(container.textView.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(container.textView.isAutomaticLinkDetectionEnabled)
        XCTAssertFalse(container.textView.isAutomaticDataDetectionEnabled)
    }

    @MainActor
    func testEditorKeepsPlainMarkdownStorageWhileUsingNativeFindAndSpellChecking() {
        let container = MarkdownTextViewContainer()

        XCTAssertFalse(container.textView.isRichText)
        XCTAssertFalse(container.textView.importsGraphics)
        XCTAssertTrue(container.textView.allowsUndo)
        XCTAssertTrue(container.textView.usesFindBar)
        XCTAssertTrue(container.textView.isIncrementalSearchingEnabled)
        XCTAssertTrue(container.textView.isContinuousSpellCheckingEnabled)
        XCTAssertFalse(container.textView.isGrammarCheckingEnabled)
    }

    @MainActor
    func testEditorRemovesDefaultTextContainerLineFragmentPadding() throws {
        let container = MarkdownTextViewContainer()
        let textContainer = try XCTUnwrap(container.textView.textContainer)

        XCTAssertEqual(textContainer.lineFragmentPadding, 0)
    }

    @MainActor
    func testSourceCodeModeRenderingClearsRenderedBlockIndex() {
        let container = MarkdownTextViewContainer()
        container.updateText("| Name |\n| --- |\n| Old |\nAfter\n")

        container.sourceCodeMode = true

        XCTAssertNil(container.lastRenderedDocument)
        XCTAssertNil(container.lastRenderedReparseBlocks)

        // The row "| Old |" becomes the paragraph "Old edited", as a real storage edit reports it.
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: 17, length: 7), with: "Old edited")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 17, length: 7))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 17, length: 11))
    }

    @MainActor
    func testSelectionLeavingDisplayMathReconconcealsSourceDuringPartialRender() throws {
        let container = MarkdownTextViewContainer()
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        container.updateText(source)
        let ns = source as NSString
        let mathBody = ns.range(of: "\\int")
        let heading = ns.range(of: "Blockquote")

        container.textView.setSelectedRange(NSRange(location: mathBody.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.setSelectedRange(NSRange(location: heading.location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: mathBody.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: mathBody.location + 1, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertNotNil(storage.attribute(.hiMarkdownBlockImageGlyph, at: mathBody.location, effectiveRange: nil))
    }

    @MainActor
    func testRenderingRestoresClampedSelections() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha")
        let selections = [
            NSValue(range: NSRange(location: 2, length: 0)),
            NSValue(range: NSRange(location: 50, length: 0))
        ]
        let clampedSelections = container.clampedSelectedRanges(selections, for: container.textView.string)
        container.textView.selectedRanges = selections

        container.renderSettings = EditorRenderSettings(bodyFontSize: 18, lineHeightMultiple: 1.18)

        XCTAssertTrue(container.textView.selectedRanges.allSatisfy {
            clampedSelections.contains($0)
        })
    }

    @MainActor
    func testSelectionChangeDuringRenderingDoesNotRecenterOrScheduleMoreRendering() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 420, height: 180))
        container.layoutSubtreeIfNeeded()
        let source = (0..<80)
            .map { "Line \($0) with enough text to lay out predictably." }
            .joined(separator: "\n")
        container.updateText(source)
        container.typewriterMode = true
        container.textView.setSelectedRange((source as NSString).range(of: "Line 70"))
        container.scrollView.contentView.scroll(to: .zero)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { _ in }
        ))

        container.isApplyingRendering = true
        coordinator.textViewDidChangeSelection(Notification(
            name: NSTextView.didChangeSelectionNotification,
            object: container.textView
        ))
        container.isApplyingRendering = false

        XCTAssertEqual(container.scrollView.contentView.bounds.origin.y, 0)
    }

    @MainActor
    func testDeferredTextUpdateRendersSmallDocumentsImmediately() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 520)

        container.updateTextDeferringRender(source)

        let ns = source as NSString
        let bodyRange = ns.range(of: "\\int")
        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "small documents should not flash raw display-math source while waiting for a deferred render tick"
        )
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
    }

    @MainActor
    func testDeferredTextUpdateRendersMediumDocumentsWithMathImmediately() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        \(String(repeating: "A medium visual sample paragraph that should still open as rendered Markdown.\n", count: 260))
        """
        XCTAssertGreaterThan((source as NSString).length, 12_000)

        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 520)

        container.updateTextDeferringRender(source)

        let ns = source as NSString
        let bodyRange = ns.range(of: "\\int")
        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertNotNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "medium visual documents should not flash raw display-math source on first open"
        )
        XCTAssertEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
    }

    @MainActor
    func testDeferredTextUpdateStillDefersLargeDocuments() throws {
        let source = """
        ## Math

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        \(String(repeating: "A long paragraph that keeps document switches cheap.\n", count: 1_600))
        """
        XCTAssertGreaterThan((source as NSString).length, 64_000)
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 520)

        container.updateTextDeferringRender(source)

        let ns = source as NSString
        let bodyRange = ns.range(of: "\\int")
        let storage = try XCTUnwrap(container.textView.textStorage)
        XCTAssertNil(
            storage.attribute(.hiMarkdownBlockImageGlyph, at: bodyRange.location, effectiveRange: nil),
            "large documents should still defer the expensive first render to keep tab/document switches responsive"
        )
        XCTAssertNotEqual(
            storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
    }

    @MainActor
    func testRenderableGlyphRangeRejectsInvalidRangesAndClampsOverlongRanges() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta\n")
        container.textView.layoutManager?.ensureLayout(for: container.textView.textContainer!)

        XCTAssertNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(
            location: NSNotFound,
            length: 1
        )))
        XCTAssertNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: 0, length: 0)))
        XCTAssertNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: 100, length: 1)))
        XCTAssertNotNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: 2, length: 200)))
    }

    @MainActor
    func testRenderSettingsUpdateEditorTypography() {
        let container = MarkdownTextViewContainer()
        container.renderSettings = EditorRenderSettings(bodyFontSize: 21, lineHeightMultiple: 1.4)
        container.updateText("Plain paragraph")

        let font = try! XCTUnwrap(container.textView.textStorage?.attribute(
            .font,
            at: 0,
            effectiveRange: nil
        ) as? NSFont)
        let paragraph = try! XCTUnwrap(container.textView.textStorage?.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle)

        XCTAssertEqual(font.pointSize, 21)
        XCTAssertEqual(paragraph.lineHeightMultiple, 1.4, accuracy: 0.001)
    }

    @MainActor
    func testRenderingSkipsUnchangedSnapshot() {
        let container = MarkdownTextViewContainer()
        container.updateText("Plain paragraph")
        let testKey = NSAttributedString.Key("HiMarkdownRenderSkipTest")
        container.textView.textStorage?.addAttribute(
            testKey,
            value: "preserved",
            range: NSRange(location: 0, length: 1)
        )

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(
            container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil) as? String,
            "preserved"
        )
    }

    @MainActor
    func testRenderingRunsWhenSelectionSnapshotChanges() {
        let container = MarkdownTextViewContainer()
        container.updateText("**Strong**")
        let testKey = NSAttributedString.Key("HiMarkdownRenderSkipTest")
        container.textView.textStorage?.addAttribute(testKey, value: "removed", range: NSRange(location: 0, length: 1))

        container.textView.setSelectedRange(NSRange(location: 2, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertNil(container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil))
    }

    @MainActor
    func testSpellCheckExclusionRenderingSurvivesRapidDocumentShortening() {
        let container = MarkdownTextViewContainer()
        container.textView.isContinuousSpellCheckingEnabled = true
        container.updateText("""
        ```swift
        let misspelledIdentifier = 1
        ```
        """)

        container.updateText("Short")
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Short")
        XCTAssertEqual(container.textView.textStorage?.length, 5)
        XCTAssertNil(container.textView.textStorage?.attribute(.spellingState, at: 0, effectiveRange: nil))
    }
}

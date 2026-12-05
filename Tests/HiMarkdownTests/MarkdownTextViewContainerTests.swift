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

        XCTAssertEqual(container.textView.placeholderDrawingColor, palette.color(.secondaryText).withAlphaComponent(0.72))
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

        XCTAssertEqual(container.textView.activeMathPreviewSeparatorColor, palette.color(.secondaryText).withAlphaComponent(0.18))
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

        XCTAssertEqual(container.textView.activeMathPreviewSeparatorColor, palette.color(.secondaryText).withAlphaComponent(0.22))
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
            let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: loc, length: (marker as NSString).length), actualCharacterRange: nil)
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
    func testOutlineSectionMoveReordersSourceAndPlacesCaretOnHeading() {
        let container = MarkdownTextViewContainer()
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n\n# C\n\nccc\n"
        container.updateText(doc)

        let bLocation = MarkdownOutline.items(for: doc).first { $0.title == "B" }!.sourceRange.location
        XCTAssertTrue(container.applyOutlineSectionMove(headingLocation: bLocation, move: .down))

        XCTAssertEqual(container.textView.string, "# A\n\naaa\n\n# C\n\nccc\n\n# B\n\nbbb\n")
        let caret = container.textView.selectedRange().location
        XCTAssertTrue((container.textView.string as NSString).substring(from: caret).hasPrefix("# B"))
    }

    @MainActor
    func testOutlineSectionMoveParticipatesInUndo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n"
        container.updateText(doc)

        let aLocation = MarkdownOutline.items(for: doc).first { $0.title == "A" }!.sourceRange.location
        XCTAssertTrue(container.applyOutlineSectionMove(headingLocation: aLocation, move: .down))
        XCTAssertNotEqual(container.textView.string, doc)

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(container.textView.string, doc)
    }

    @MainActor
    func testOutlineSectionMoveReturnsFalseWhenNoSibling() {
        let container = MarkdownTextViewContainer()
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n"
        container.updateText(doc)

        let aLocation = MarkdownOutline.items(for: doc).first { $0.title == "A" }!.sourceRange.location
        XCTAssertFalse(container.applyOutlineSectionMove(headingLocation: aLocation, move: .up))
        XCTAssertEqual(container.textView.string, doc)
    }

    @MainActor
    func testEditorUsesNativeSmartInsertDeleteSpacing() {
        let container = MarkdownTextViewContainer()

        XCTAssertTrue(container.textView.smartInsertDeleteEnabled)
    }

    @MainActor
    func testJumpToNextHeadingMovesCaretToNextHeadingStart() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n\n# C\n\nccc"
        container.updateText(doc)
        container.textView.setSelectedRange(NSRange(location: 5, length: 0)) // inside "aaa"

        container.jumpToNextHeading()

        let cursor = container.textView.selectedRange().location
        XCTAssertTrue((container.textView.string as NSString).substring(from: cursor).hasPrefix("# B"))
    }

    @MainActor
    func testJumpToPreviousHeadingMovesCaretBack() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let doc = "# A\n\naaa\n\n# B\n\nbbb"
        container.updateText(doc)
        container.textView.setSelectedRange(NSRange(location: (doc as NSString).length, length: 0))

        container.jumpToPreviousHeading()

        let cursor = container.textView.selectedRange().location
        XCTAssertTrue((container.textView.string as NSString).substring(from: cursor).hasPrefix("# B"))
    }

    @MainActor
    func testJumpToHeadingIsNoOpWhenNoTargetExists() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let doc = "no headings here"
        container.updateText(doc)
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        container.jumpToNextHeading()
        container.jumpToPreviousHeading()

        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testJumpToHeadingRefreshesOutlineCacheAfterTextUpdate() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("no headings here")
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        container.jumpToNextHeading()

        let doc = "intro\n\n# Fresh\n\nbody"
        container.updateText(doc)
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        container.jumpToNextHeading()

        let cursor = container.textView.selectedRange().location
        XCTAssertTrue((container.textView.string as NSString).substring(from: cursor).hasPrefix("# Fresh"))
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
    func testContextMenuExposesCommonWritingCommands() throws {
        let container = MarkdownTextViewContainer()
        let menu = NSMenu()

        container.textView.appendWritingContextMenuItems(to: menu)

        let writingMenu = try XCTUnwrap(menu.item(withTitle: "Writing")?.submenu)
        XCTAssertEqual(
            writingMenu.items.map(\.title),
            markdownTextViewExpectedWritingContextMenuTitles()
        )

        let paragraphMenu = try XCTUnwrap(writingMenu.item(withTitle: "Paragraph")?.submenu)
        XCTAssertEqual(
            paragraphMenu.items.map(\.title),
            AppCommandDefinition.headingCommands.prefix(4).map(\.title)
        )
    }

    @MainActor
    func testContextMenuReusesMenuBarWritingShortcuts() throws {
        let container = MarkdownTextViewContainer()
        let menu = NSMenu()

        container.textView.appendWritingContextMenuItems(to: menu)

        let writingMenu = try XCTUnwrap(menu.item(withTitle: "Writing")?.submenu)
        let boldItem = try XCTUnwrap(writingMenu.item(withTitle: "Bold"))
        XCTAssertEqual(boldItem.keyEquivalent, "b")
        XCTAssertEqual(boldItem.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask), .command)
        XCTAssertEqual(boldItem.toolTip, "Apply bold Markdown formatting. (⌘B)")

        let codeBlockItem = try XCTUnwrap(writingMenu.item(withTitle: "Code Block"))
        XCTAssertEqual(codeBlockItem.keyEquivalent, "c")
        XCTAssertEqual(codeBlockItem.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask), [.command, .option])
        XCTAssertEqual(codeBlockItem.toolTip, "Wrap the current block in a fenced code block. (⌥⌘C)")

        let hardLineBreakItem = try XCTUnwrap(writingMenu.item(withTitle: "Hard Line Break"))
        XCTAssertEqual(hardLineBreakItem.keyEquivalent, "\r")
        XCTAssertEqual(
            hardLineBreakItem.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask),
            .shift
        )
        XCTAssertEqual(hardLineBreakItem.toolTip, "Insert a Markdown hard line break. (⇧↩)")

        let openLinkItem = try XCTUnwrap(writingMenu.item(withTitle: "Open Link"))
        XCTAssertEqual(openLinkItem.keyEquivalent, "\r")
        XCTAssertEqual(openLinkItem.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask), .command)
        XCTAssertEqual(openLinkItem.toolTip, "Open the Markdown link at the insertion point. (⌘↩)")
    }

    @MainActor
    func testContextMenuDisablesTaskCheckboxCommandOutsideTaskLines() throws {
        let container = MarkdownTextViewContainer()
        container.updateText("Paragraph\n\n- [ ] Task body\n")
        let menu = NSMenu()

        container.textView.setSelectedRange(NSRange(location: 2, length: 0))
        container.textView.appendWritingContextMenuItems(to: menu)

        let writingMenu = try XCTUnwrap(menu.item(withTitle: "Writing")?.submenu)
        let item = try XCTUnwrap(writingMenu.item(withTitle: "Toggle Task Checkbox"))
        XCTAssertFalse(item.isEnabled)
    }

    @MainActor
    func testContextMenuEnablesTaskCheckboxCommandOnTaskLines() throws {
        let container = MarkdownTextViewContainer()
        let source = "Paragraph\n\n- [ ] Task body\n"
        container.updateText(source)
        let menu = NSMenu()

        container.textView.setSelectedRange(NSRange(location: (source as NSString).range(of: "Task body").location, length: 0))
        container.textView.appendWritingContextMenuItems(to: menu)

        let writingMenu = try XCTUnwrap(menu.item(withTitle: "Writing")?.submenu)
        let item = try XCTUnwrap(writingMenu.item(withTitle: "Toggle Task Checkbox"))
        XCTAssertTrue(item.isEnabled)
    }

    @MainActor
    func testContextMenuGroupsTableCommandsInSubmenu() throws {
        let container = MarkdownTextViewContainer()
        let menu = NSMenu()

        container.textView.appendTableMenuItems(to: menu)

        let tableMenu = try XCTUnwrap(menu.item(withTitle: "Table")?.submenu)
        XCTAssertEqual(
            tableMenu.items.map(\.title),
            [
                "Insert Row Above",
                "Insert Row Below",
                "Move Row Up",
                "Move Row Down",
                "",
                "Insert Column Left",
                "Insert Column Right",
                "Move Column Left",
                "Move Column Right",
                "",
                "Align Column Left",
                "Align Column Center",
                "Align Column Right",
                "Clear Column Alignment",
                "",
                "Delete Row",
                "Delete Column",
                "",
                "Format Table",
                "Sort Column Ascending",
                "Sort Column Descending",
            ]
        )
        XCTAssertTrue(tableMenu.items[4].isSeparatorItem)
        XCTAssertTrue(tableMenu.items[9].isSeparatorItem)
        XCTAssertTrue(tableMenu.items[14].isSeparatorItem)
        XCTAssertTrue(tableMenu.items[17].isSeparatorItem)
    }

    @MainActor
    func testContextMenuHeadingCommandsReuseStructuredHeadingEdits() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Title")
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        container.applyHeading2Style()

        XCTAssertEqual(container.textView.string, "## Title")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 3, length: 0))
    }

    @MainActor
    func testContextMenuCodeBlockCommandUsesStructuredBlockEdit() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "let x = 1\nprint(x)"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: (source as NSString).length))

        container.applyCodeBlockStyle()

        XCTAssertEqual(container.textView.string, "```\nlet x = 1\nprint(x)\n```")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 4, length: 18))
    }

    @MainActor
    func testContextMenuThematicBreakCommandUsesStructuredBlockEdit() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Intro")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        container.applyThematicBreakStyle()

        XCTAssertEqual(container.textView.string, "Intro\n---\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 10, length: 0))
    }

    @MainActor
    func testEditorRemovesDefaultTextContainerLineFragmentPadding() throws {
        let container = MarkdownTextViewContainer()
        let textContainer = try XCTUnwrap(container.textView.textContainer)

        XCTAssertEqual(textContainer.lineFragmentPadding, 0)
    }

    @MainActor
    func testRecordsPendingReparseRangeForTextEdit() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 6, length: 10))
    }

    @MainActor
    func testInvalidPendingSourceEditFallsBackToFullDocumentReparse() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: -1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 22))
    }

    @MainActor
    func testCoalescesPendingReparseRangesAcrossMultipleTextEdits() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 2, length: 1))
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 18, length: 1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 22))
    }

    @MainActor
    func testPendingReparseRangeUsesLastRenderedBlockIndexForInFlightEdit() {
        let container = MarkdownTextViewContainer()
        container.updateText("| Name |\n| --- |\n| Old |\nAfter\n")
        container.textView.string = "| Name |\n| --- |\nOld edited\nAfter\n"

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 18, length: 3))

        // Window maps the table's pre-edit range into the +3-grown source (== full parse), not the un-mapped {0,28}.
        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 0, length: 34))
    }

    @MainActor
    func testRenderingCachesSourceOrderedReparseBlocks() {
        let container = MarkdownTextViewContainer()
        container.updateText("Intro\n```swift\nlet value = 1\n```\n")

        let reparseBlocks = container.lastRenderedReparseBlocks ?? []

        XCTAssertFalse(reparseBlocks.isEmpty)
        XCTAssertTrue(MarkdownReparseWindowPlanner.blocksAreSourceOrdered(reparseBlocks))
        XCTAssertEqual(reparseBlocks.first?.sourceRange, NSRange(location: 0, length: 5))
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
    func testSourceCodeModePendingReparseRangeDoesNotExpandCurrentTable() {
        let container = MarkdownTextViewContainer()
        container.updateText("| Name |\n| --- |\n| Old |\nAfter\n")
        container.sourceCodeMode = true

        container.recordPendingSourceEdit(affectedRange: NSRange(location: 20, length: 1))

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 17, length: 8))
    }


    @MainActor
    func testStructuredReplacementsApplyInSourceOrderRegardlessOfInputOrder() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)

        container.applyStructuredReplacements(
            [
                (range: (source as NSString).range(of: "Beta"), replacement: "B"),
                (range: (source as NSString).range(of: "Alpha"), replacement: "A")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, "A B Gamma")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 1, length: 0))
    }

    @MainActor
    func testDirectStructuredEditRecordsPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.apply(
            replacementString: "X",
            replacementRange: NSRange(location: 8, length: 1),
            selectedRangeAfterEdit: NSRange(location: 9, length: 0)
        )

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 6, length: 10))
    }

    @MainActor
    func testStructuredReplacementsRecordCoalescedPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")

        container.applyStructuredReplacements(
            [
                (range: NSRange(location: 8, length: 1), replacement: "X"),
                (range: NSRange(location: 18, length: 1), replacement: "Y"),
            ],
            selectedRangeAfterEdit: NSRange(location: 9, length: 0)
        )

        XCTAssertEqual(container.pendingReparseRange, NSRange(location: 6, length: 16))
    }

    @MainActor
    func testStructuredReplacementsIgnoreOverlappingRanges() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        container.applyStructuredReplacements(
            [
                (range: NSRange(location: 0, length: 8), replacement: "A"),
                (range: NSRange(location: 6, length: 4), replacement: "B")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testStructuredReplacementsIgnoreOutOfBoundsRanges() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: 5))

        container.applyStructuredReplacements(
            [
                (range: NSRange(location: 0, length: 5), replacement: "A"),
                (range: NSRange(location: 100, length: 1), replacement: "B")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 0, length: 5))
    }

    @MainActor
    func testStructuredReplacementsAreAtomicWhenAReplacementIsRejected() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))
        let denyingDelegate = MarkdownTextViewDenyingChangeDelegate(deniedRange: (source as NSString).range(of: "Beta"))
        container.textView.delegate = denyingDelegate

        container.applyStructuredReplacements(
            [
                (range: (source as NSString).range(of: "Alpha"), replacement: "A"),
                (range: (source as NSString).range(of: "Beta"), replacement: "B")
            ],
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testDirectStructuredEditRejectsInvalidReplacementRange() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        container.apply(
            replacementString: "X",
            replacementRange: NSRange(location: -1, length: 0),
            selectedRangeAfterEdit: NSRange(location: 1, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testDirectStructuredEditRejectsInvalidSelectionAfterEdit() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        container.apply(
            replacementString: "B",
            replacementRange: NSRange(location: 6, length: 4),
            selectedRangeAfterEdit: NSRange(location: 100, length: 0)
        )

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testRenderingConsumesPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertNil(container.pendingReparseRange)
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
        XCTAssertEqual(storage.attribute(.foregroundColor, at: mathBody.location, effectiveRange: nil) as? NSColor, NSColor.clear)
        XCTAssertEqual(storage.attribute(.foregroundColor, at: mathBody.location + 1, effectiveRange: nil) as? NSColor, NSColor.clear)
        XCTAssertNotNil(storage.attribute(.hiMarkdownBlockImageGlyph, at: mathBody.location, effectiveRange: nil))
    }

    @MainActor
    func testRenderingRecordsConsumedReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.lastConsumedReparseRange, NSRange(location: 6, length: 10))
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
    func testExternalTextUpdateClearsPendingReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))

        container.updateText("Replacement")

        XCTAssertNil(container.pendingReparseRange)
    }

    @MainActor
    func testExternalTextUpdateClearsConsumedReparseRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta text\nGamma\n")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 8, length: 1))
        container.applyMarkdownRendering(preservingSelection: true)

        container.updateText("Replacement")

        XCTAssertNil(container.lastConsumedReparseRange)
    }

    @MainActor
    func testToggleTaskListCompletionUpdatesSourceText() {
        let container = MarkdownTextViewContainer()
        container.updateText("- [ ] Write product spec")

        XCTAssertTrue(container.toggleTaskListCompletion(at: 3))

        XCTAssertEqual(container.textView.string, "- [x] Write product spec")
    }

    @MainActor
    func testToggleTaskListCompletionLeavesNonCheckboxTextUnchanged() {
        let container = MarkdownTextViewContainer()
        container.updateText("- [ ] Write product spec")

        XCTAssertFalse(container.toggleTaskListCompletion(at: 8))

        XCTAssertEqual(container.textView.string, "- [ ] Write product spec")
    }

    @MainActor
    func testReturnEditDoesNotApplyStructuredEditWithMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "- apple\n- "
        let selections = [
            NSValue(range: NSRange(location: 10, length: 0)),
            NSValue(range: NSRange(location: 2, length: 0))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections
        let normalizedSelections = container.textView.selectedRanges

        XCTAssertFalse(container.applyReturnEdit(in: NSRange(location: 10, length: 0)))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, normalizedSelections)
    }

    @MainActor
    func testPairedDelimiterTypingRejectsInvalidReplacementRange() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertFalse(container.applyPairedDelimiterTypingEdit(
            delimiter: "`",
            replacementRange: NSRange(location: 0, length: -1)
        ))
        XCTAssertFalse(container.applyPairedDelimiterTypingEdit(
            delimiter: "`",
            replacementRange: NSRange(location: 6, length: 0)
        ))
        XCTAssertEqual(container.textView.string, "Alpha")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testSelectCurrentLineDoesNotCollapseMultipleSelections() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Alpha\nBeta\nGamma"
        let selections = [
            NSValue(range: NSRange(location: 1, length: 1)),
            NSValue(range: NSRange(location: 8, length: 1))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        container.selectCurrentLine()

        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testSelectCurrentWordDoesNotCollapseMultipleSelections() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Alpha Beta Gamma"
        let selections = [
            NSValue(range: NSRange(location: 1, length: 1)),
            NSValue(range: NSRange(location: 7, length: 1))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        container.selectCurrentWord()

        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testSelectParagraphMenuNotificationSelectsCurrentParagraph() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha paragraph.\n\nBeta paragraph.\nStill beta.")
        container.textView.setSelectedRange(NSRange(location: 24, length: 0))

        NotificationCenter.default.post(name: .selectHiMarkdownParagraph, object: nil)

        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 18, length: 27))
    }

    @MainActor
    func testSelectCurrentParagraphDoesNotCollapseMultipleSelections() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Alpha paragraph.\n\nBeta paragraph."
        let selections = [
            NSValue(range: NSRange(location: 1, length: 1)),
            NSValue(range: NSRange(location: 20, length: 1))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        container.selectCurrentParagraph()

        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testDuplicateLineMenuNotificationDuplicatesCurrentLine() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha\nBeta\nGamma")
        container.textView.setSelectedRange(NSRange(location: 8, length: 0))

        NotificationCenter.default.post(name: .duplicateHiMarkdownLine, object: nil)

        XCTAssertEqual(container.textView.string, "Alpha\nBeta\nBeta\nGamma")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 13, length: 0))
    }

    @MainActor
    func testDuplicateLineMenuNotificationDuplicatesTouchedLinesForSelection() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha\nBeta\nGamma\nDelta")
        container.textView.setSelectedRange(NSRange(location: 8, length: 8))

        NotificationCenter.default.post(name: .duplicateHiMarkdownLine, object: nil)

        XCTAssertEqual(container.textView.string, "Alpha\nBeta\nGamma\nBeta\nGamma\nDelta")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 19, length: 8))
    }

    @MainActor
    func testDeleteLineMenuNotificationDeletesTouchedLinesForSelection() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha\nBeta\nGamma\nDelta")
        container.textView.setSelectedRange(NSRange(location: 8, length: 8))

        NotificationCenter.default.post(name: .deleteHiMarkdownLine, object: nil)

        XCTAssertEqual(container.textView.string, "Alpha\nDelta")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testMoveLineDownMenuNotificationMovesTouchedLines() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha\nBeta\nGamma\nDelta")
        container.textView.setSelectedRange(NSRange(location: 8, length: 8))

        NotificationCenter.default.post(name: .moveHiMarkdownLineDown, object: nil)

        XCTAssertEqual(container.textView.string, "Alpha\nDelta\nBeta\nGamma")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 14, length: 8))
    }

    @MainActor
    func testGoToLineNotificationSelectsRequestedLineStart() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha\nBeta\nGamma\nDelta")

        NotificationCenter.default.post(name: .goToHiMarkdownLine, object: 3)

        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 11, length: 0))
    }

    @MainActor
    func testGoToLinePromptReceivesCurrentLineAsDefault() {
        var promptedLine: Int?
        let container = MarkdownTextViewContainer(requestLineNumber: { _, currentLine in
            promptedLine = currentLine
            return 1
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [], backing: .buffered, defer: false)
        window.contentView = container
        window.makeFirstResponder(container.textView)
        container.updateText("Alpha\nBeta\nGamma")
        container.textView.setSelectedRange(NSRange(location: 8, length: 0))

        NotificationCenter.default.post(name: .goToHiMarkdownLine, object: nil)

        XCTAssertEqual(promptedLine, 2)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testGoToLinePromptUsesSafeSelectionLocationForMultipleSelections() {
        var promptedLine: Int?
        let container = MarkdownTextViewContainer(requestLineNumber: { _, currentLine in
            promptedLine = currentLine
            return nil
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [], backing: .buffered, defer: false)
        window.contentView = container
        window.makeFirstResponder(container.textView)
        container.updateText("Alpha\nBeta\nGamma")
        container.textView.selectedRanges = [
            NSValue(range: NSRange(location: 8, length: 0)),
            NSValue(range: NSRange(location: 14, length: 0))
        ]

        NotificationCenter.default.post(name: .goToHiMarkdownLine, object: nil)

        XCTAssertEqual(promptedLine, 2)
    }

    @MainActor
    func testStrongStyleDoesNotModifyMultipleSelections() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Alpha Beta Gamma"
        let selections = [
            NSValue(range: NSRange(location: 0, length: 5)),
            NSValue(range: NSRange(location: 11, length: 5))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        container.applyStrongStyle()

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testClearFormattingDoesNotModifyMultipleSelections() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "**Alpha** _Beta_"
        let selections = [
            NSValue(range: NSRange(location: 2, length: 5)),
            NSValue(range: NSRange(location: 11, length: 4))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        container.clearFormatting()

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testTableScaffoldDoesNotReplaceMultipleSelections() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Alpha Beta Gamma"
        let selections = [
            NSValue(range: NSRange(location: 0, length: 5)),
            NSValue(range: NSRange(location: 11, length: 5))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        container.insertTableScaffold()

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testTableScaffoldPreservesCRLFLineEndingsNearInsertionPoint() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Intro\r\nOutro")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        container.insertTableScaffold()

        XCTAssertEqual(
            container.textView.string,
            "Intro\r\n| Header 1 | Header 2 | Header 3 |\r\n| -------- | -------- | -------- |\r\n| Cell     | Cell     | Cell     |\r\nOutro"
        )
        // Caret lands just before the frozen-presentation table; the "Header 1"
        // placeholder is selected in the opened cell editor, not the document.
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 7, length: 0))
    }

    @MainActor
    func testHardLineBreakCommandDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha Beta Gamma"
        let selections = [
            NSValue(range: NSRange(location: 0, length: 5)),
            NSValue(range: NSRange(location: 11, length: 5))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyHardLineBreakEdit())
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testEmptyMarkupPairDeletionDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "Make ****bold and __italic"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 0)),
            NSValue(range: NSRange(location: 18, length: 2))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyEmptyMarkupPairDeletionEdit())
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testHardLineBreakBackwardDeletionDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "Alpha  \n Beta\nGamma"
        let selections = [
            NSValue(range: NSRange(location: 8, length: 0)),
            NSValue(range: NSRange(location: 14, length: 5))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyHardLineBreakBackwardDeletionEdit())
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testEmptyMarkupPairForwardDeletionDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "Make ****bold and __italic"
        let selections = [
            NSValue(range: NSRange(location: 5, length: 0)),
            NSValue(range: NSRange(location: 18, length: 2))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyEmptyMarkupPairForwardDeletionEdit())
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testIndentationCommandDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "- Alpha\n- Beta"
        let selections = [
            NSValue(range: NSRange(location: 0, length: 7)),
            NSValue(range: NSRange(location: 8, length: 6))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.applyIndentationEdit(.indent))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testIndentMenuNotificationAppliesIndentationEdit() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "- Parent\n- Alpha"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 11, length: 0))

        NotificationCenter.default.post(name: .increaseHiMarkdownIndent, object: nil)

        XCTAssertEqual(container.textView.string, "- Parent\n  - Alpha")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 13, length: 0))
    }

    @MainActor
    func testOutdentMenuNotificationAppliesOutdentEdit() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "  - Alpha"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 2, length: 0))

        NotificationCenter.default.post(name: .decreaseHiMarkdownIndent, object: nil)

        XCTAssertEqual(container.textView.string, "- Alpha")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testTypewriterModeDoesNotRecenterMultipleSelections() {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 420, height: 180))
        container.layoutSubtreeIfNeeded()
        let source = (0..<80)
            .map { "Line \($0) with enough text to lay out predictably." }
            .joined(separator: "\n")
        let bottomRange = (source as NSString).range(of: "Line 70")
        let topRange = (source as NSString).range(of: "Line 2")
        let selections = [
            NSValue(range: bottomRange),
            NSValue(range: topRange)
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections
        let normalizedSelections = container.textView.selectedRanges
        container.scrollView.contentView.scroll(to: .zero)

        container.typewriterMode = true

        XCTAssertEqual(container.scrollView.contentView.bounds.origin.y, 0)
        XCTAssertEqual(container.textView.selectedRanges, normalizedSelections)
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
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: container.textView))
        container.isApplyingRendering = false

        XCTAssertEqual(container.scrollView.contentView.bounds.origin.y, 0)
    }

    @MainActor
    func testShiftReturnUsesTheMarkdownHardBreakFromTheKeyboard() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let cases = [
            ("Alpha", "Alpha  \nBeta"),
            ("- Alpha", "- Alpha  \n  Beta"),
            ("> Alpha", "> Alpha  \n> Beta"),
            ("```sh\nalpha\n```", "```sh\nalpha\nBeta\n```"),
        ]
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        ))
        for (initial, expected) in cases {
            source = initial
            container.updateText(initial)
            let offset = initial.hasPrefix("```") ? initial.utf16.count - 4 : initial.utf16.count
            view.setSelectedRange(NSRange(location: offset, length: 0))
            view.keyDown(with: event)
            view.insertText("Beta", replacementRange: view.selectedRange())
            XCTAssertEqual(source, expected)
        }
    }

    @MainActor
    func testHardLineBreakCommandInsertsMarkdownHardBreak() {
        let container = MarkdownTextViewContainer()
        container.updateText("First line")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyHardLineBreakEdit())

        XCTAssertEqual(container.textView.string, "First  \n line")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 8, length: 0))
    }

    @MainActor
    func testHardLineBreakCommandContinuesListIndentation() {
        let container = MarkdownTextViewContainer()
        container.updateText("- First item")
        container.textView.setSelectedRange(NSRange(location: 12, length: 0))

        XCTAssertTrue(container.applyHardLineBreakEdit())

        XCTAssertEqual(container.textView.string, "- First item  \n  ")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 17, length: 0))
    }

    @MainActor
    func testHardLineBreakMenuNotificationInsertsMarkdownHardBreak() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("First line")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        NotificationCenter.default.post(name: .applyHiMarkdownHardLineBreak, object: nil)

        XCTAssertEqual(container.textView.string, "First  \n line")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 8, length: 0))
    }

    @MainActor
    func testInsertLineBreakCommandInsertsMarkdownHardBreak() {
        let container = MarkdownTextViewContainer()
        var source = "First line"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertLineBreak(_:))
        ))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertEqual(container.textView.string, "First  \n line")
        XCTAssertEqual(source, "First  \n line")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 8, length: 0))
    }

    @MainActor
    func testFootnoteMenuNotificationInsertsReferenceAndDefinition() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Alpha beta")
        container.textView.setSelectedRange(NSRange(location: 6, length: 4))

        NotificationCenter.default.post(name: .applyHiMarkdownFootnote, object: nil)

        XCTAssertEqual(container.textView.string, "Alpha beta[^1]\n\n[^1]: ")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 22, length: 0))
    }

    @MainActor
    func testTaskListMenuNotificationAppliesTaskListEdit() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Buy milk")
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        NotificationCenter.default.post(name: .applyHiMarkdownTaskList, object: nil)

        XCTAssertEqual(container.textView.string, "- [ ] Buy milk")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 10, length: 0))
    }

    @MainActor
    func testBackspaceDeletesOneCharacterInLiteralMarkdownExamples() {
        let cases = [
            ("```markdown\n- item\n```", "item"),
            ("```sh\n# comment\n```", "comment"),
            ("$$\n> value\n$$", "value"),
            ("---\nitems:\n- first\n---", "first"),
            ("<div>\n> quoted\n</div>", "quoted"),
            ("<!--\n1. example\n-->", "example"),
            ("```\nvalue  \nnext\n```", "next")
        ]
        let container = MarkdownTextViewContainer()
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        container.textView.delegate = coordinator
        for (sample, target) in cases {
            source = sample
            container.updateText(source)
            container.applyMarkdownRendering(preservingSelection: false)
            let location = (source as NSString).range(of: target).location
            let expected = (source as NSString).replacingCharacters(in: NSRange(location: location - 1, length: 1), with: "")
            container.textView.setSelectedRange(NSRange(location: location, length: 0))
            container.textView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            XCTAssertEqual(container.textView.string, expected, sample)
        }
        withExtendedLifetime(coordinator) {}
    }

    @MainActor
    func testSourceModeBackspaceDeletesOnlyTheNewlineAfterTrailingSpaces() {
        let container = MarkdownTextViewContainer()
        container.sourceCodeMode = true
        container.updateText("one  \ntwo")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))
        XCTAssertFalse(container.applyHardLineBreakBackwardDeletionEdit())
    }

    @MainActor
    func testBackspaceAtHardLineBreakContinuationRemovesWholeBreak() {
        let container = MarkdownTextViewContainer()
        container.updateText("- First item  \n  second")
        container.textView.setSelectedRange(NSRange(location: 17, length: 0))

        XCTAssertTrue(container.applyHardLineBreakBackwardDeletionEdit())

        XCTAssertEqual(container.textView.string, "- First itemsecond")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 12, length: 0))
    }

    @MainActor
    func testTypingAsteriskInsertsPairedDelimiter() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make bold")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        container.textView.insertText("*", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Make **bold")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testTypingDelimiterWithNotFoundReplacementUsesSafeSingleSelection() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make bold")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyPairedDelimiterTypingEdit(
            delimiter: "*",
            replacementRange: NSRange(location: NSNotFound, length: 0)
        ))

        XCTAssertEqual(container.textView.string, "Make **bold")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testTypingDelimiterWithNotFoundReplacementRejectsMultipleSelections() {
        let container = MarkdownTextViewContainer()
        let source = "Make bold"
        let selections = [
            NSValue(range: NSRange(location: 0, length: 4)),
            NSValue(range: NSRange(location: 5, length: 4))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections
        let normalizedSelections = container.textView.selectedRanges

        XCTAssertFalse(container.applyPairedDelimiterTypingEdit(
            delimiter: "*",
            replacementRange: NSRange(location: NSNotFound, length: 0)
        ))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, normalizedSelections)
    }

    @MainActor
    func testTypingUnderscoreInsertsPairedDelimiter() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make ")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        container.textView.insertText("_", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Make __")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testTypingDoubleQuoteInsertsPairedQuotes() {
        let container = MarkdownTextViewContainer()
        container.updateText("Say hello")
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        container.textView.insertText("\"", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Say \"\"hello")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testTypingSingleQuoteInsertsPairedQuotes() {
        let container = MarkdownTextViewContainer()
        container.updateText("Say ")
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        container.textView.insertText("'", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Say ''")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testTypingUnderscoreInsideWordKeepsNativeInsertion() {
        let container = MarkdownTextViewContainer()
        container.updateText("snakecase")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        container.textView.insertText("_", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "snake_case")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testTypingSingleQuoteInsideWordKeepsNativeInsertion() {
        let container = MarkdownTextViewContainer()
        container.updateText("dont")
        container.textView.setSelectedRange(NSRange(location: 3, length: 0))

        container.textView.insertText("'", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "don't")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 4, length: 0))
    }

    @MainActor
    func testTypingDelimiterOverSelectionWrapsSelection() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make bold")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        container.textView.insertText("*", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Make *bold*")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testTypingBracketOverSelectionWrapsSelection() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read docs")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        container.textView.insertText("[", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Read [docs]")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 4))
    }

    @MainActor
    func testTypingClosingBracketSkipsExistingBracket() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read []")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))

        container.textView.insertText("]", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Read []")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 7, length: 0))
    }

    @MainActor
    func testTypingClosingParenthesisSkipsExistingParenthesis() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read [docs]()")
        container.textView.setSelectedRange(NSRange(location: 12, length: 0))

        container.textView.insertText(")", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Read [docs]()")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 13, length: 0))
    }

    @MainActor
    func testBackspaceInsideEmptyBracketPairDeletesWholePair() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read []docs")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairDeletionEdit())

        XCTAssertEqual(container.textView.string, "Read docs")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testForwardDeleteBeforeEmptyBracketPairDeletesWholePair() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read []docs")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairForwardDeletionEdit())

        XCTAssertEqual(container.textView.string, "Read docs")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testBackspaceInsideEmptyUnderscorePairDeletesWholePair() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make __italic")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairDeletionEdit())

        XCTAssertEqual(container.textView.string, "Make italic")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testForwardDeleteBeforeEmptyUnderscorePairDeletesWholePair() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make __italic")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairForwardDeletionEdit())

        XCTAssertEqual(container.textView.string, "Make italic")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testTypingClosingDelimiterSkipsExistingDelimiter() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make **bold")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))

        container.textView.insertText("*", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Make **bold")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 7, length: 0))
    }

    @MainActor
    func testTypingPairedDelimiterParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        container.updateText("Make bold")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        container.textView.insertText("*", replacementRange: container.textView.selectedRange())
        XCTAssertEqual(container.textView.string, "Make **bold")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Make bold")

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Make **bold")
    }

    @MainActor
    func testHardLineBreakCommandParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        container.updateText("First line")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyHardLineBreakEdit())
        XCTAssertEqual(container.textView.string, "First  \n line")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "First line")

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "First  \n line")
    }

    @MainActor
    func testEmptyMarkupPairDeletionCommandRemovesWholePair() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make ****bold")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairDeletionEdit())

        XCTAssertEqual(container.textView.string, "Make bold")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testEmptyLinkScaffoldDeletionCommandRemovesWholeScaffold() {
        let container = MarkdownTextViewContainer()
        container.updateText("Visit []()now")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairDeletionEdit())

        XCTAssertEqual(container.textView.string, "Visit now")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testEmptyMarkupPairForwardDeletionCommandRemovesWholePair() {
        let container = MarkdownTextViewContainer()
        container.updateText("Make ****bold")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairForwardDeletionEdit())

        XCTAssertEqual(container.textView.string, "Make bold")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testEmptyMarkupPairDeletionParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        container.updateText("Use ``code")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(container.applyEmptyMarkupPairDeletionEdit())
        XCTAssertEqual(container.textView.string, "Use code")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Use ``code")

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Use code")
    }

    @MainActor
    func testOpenLinkOpensSupportedURLAtLinkText() {
        var openedURLs: [URL] = []
        let container = MarkdownTextViewContainer(openURL: { openedURLs.append($0) })
        let source = "Read [the docs](https://example.com/docs) today."
        container.updateText(source)

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "docs").location))

        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://example.com/docs"])
    }

    @MainActor
    func testOpenLinkIgnoresNonLinkText() {
        var openedURLs: [URL] = []
        let container = MarkdownTextViewContainer(openURL: { openedURLs.append($0) })
        let source = "Read [the docs](https://example.com/docs) today."
        container.updateText(source)

        XCTAssertFalse(container.openLink(at: (source as NSString).range(of: "today").location))

        XCTAssertTrue(openedURLs.isEmpty)
    }

    @MainActor
    func testOpenLinkResolvesRelativeURLAgainstDocumentURL() {
        var openedURLs: [URL] = []
        let container = MarkdownTextViewContainer(openURL: { openedURLs.append($0) })
        let source = "Read [local notes](docs/topic.md) today."
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/README.md")
        container.updateText(source)

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "local").location))

        XCTAssertEqual(openedURLs.map { $0.path(percentEncoded: false) }, ["/Users/example/Notes/docs/topic.md"])
    }

    @MainActor
    func testOpenLinkResolvesAbsoluteLocalPathURLWithoutDocumentURL() {
        var openedURLs: [URL] = []
        let container = MarkdownTextViewContainer(openURL: { openedURLs.append($0) })
        let source = "Read [local notes](/Users/example/Notes/topic%20one.md) today."
        container.updateText(source)

        XCTAssertTrue(container.openLink(at: (source as NSString).range(of: "local").location))

        XCTAssertEqual(openedURLs.map { $0.path(percentEncoded: false) }, ["/Users/example/Notes/topic one.md"])
    }

    @MainActor
    func testOpenCurrentLinkCommandOpensLinkAtInsertionPoint() {
        var openedURLs: [URL] = []
        let editor = makeMarkdownTextViewFocusedEditor(openURL: { openedURLs.append($0) })
        let container = editor.container
        let source = "Read [the docs](https://example.com/docs) today."
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).range(of: "docs").location, length: 0))

        container.openCurrentLink()

        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://example.com/docs"])
    }

    @MainActor
    func testOpenCurrentLinkCommandOpensLinkWhenCaretIsAfterLinkText() {
        var openedURLs: [URL] = []
        let editor = makeMarkdownTextViewFocusedEditor(openURL: { openedURLs.append($0) })
        let container = editor.container
        let source = "Read [docs](https://example.com/docs) today."
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).range(of: "docs").upperBound, length: 0))

        container.openCurrentLink()

        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://example.com/docs"])
    }

    @MainActor
    func testInsertImageReferenceUsesRelativePathAtRequestedLocation() {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText("Before after")

        XCTAssertTrue(container.insertImageReference(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/diagram.png"),
            at: 7
        ))

        XCTAssertEqual(container.textView.string, "Before ![diagram](images/diagram.png)after")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 37, length: 0))
    }

    @MainActor
    func testInsertSelectedImageFileReferenceUsesSelectionAsAltText() {
        let container = MarkdownTextViewContainer(
            selectImageURL: { URL(fileURLWithPath: "/Users/example/Notes/images/chart one.png") }
        )
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText("Before Revenue chart after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 13))

        XCTAssertTrue(container.insertSelectedImageFileReference())

        XCTAssertEqual(container.textView.string, "Before ![Revenue chart](images/chart%20one.png) after")
    }

    @MainActor
    func testInsertSelectedImageFileReferenceDoesNotOpenPanelForMultipleSelections() {
        var didOpenPanel = false
        let container = MarkdownTextViewContainer(
            selectImageURL: {
                didOpenPanel = true
                return URL(fileURLWithPath: "/Users/example/Notes/images/chart.png")
            }
        )
        let source = "Before Revenue chart and diagram after"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 13)),
            NSValue(range: NSRange(location: 25, length: 7))
        ]
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.insertSelectedImageFileReference())
        XCTAssertFalse(didOpenPanel)
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testInsertImageReferenceReplacingSelectionUsesSelectionAsAltText() {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText("Before diagram after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 7))

        XCTAssertTrue(container.insertImageReferenceReplacingSelection(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/screenshot 1.png")
        ))

        XCTAssertEqual(container.textView.string, "Before ![diagram](images/screenshot%201.png) after")
    }

    @MainActor
    func testInsertImageReferenceReplacingSelectionDoesNotModifyMultipleSelections() {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        let source = "Before diagram and chart after"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 7)),
            NSValue(range: NSRange(location: 19, length: 5))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        XCTAssertFalse(container.insertImageReferenceReplacingSelection(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/screenshot 1.png")
        ))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testInsertImageReferenceReplacingSelectionParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        let source = "Before diagram after"
        let rendered = "Before ![diagram](images/screenshot%201.png) after"
        container.documentURL = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 7, length: 7))

        XCTAssertTrue(container.insertImageReferenceReplacingSelection(
            for: URL(fileURLWithPath: "/Users/example/Notes/images/screenshot 1.png")
        ))
        XCTAssertEqual(container.textView.string, rendered)
        let insertionEnd = ("Before ![diagram](images/screenshot%201.png)" as NSString).length
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: insertionEnd, length: 0))

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 14, length: 0))

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, rendered)
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: insertionEnd, length: 0))
    }

    @MainActor
    func testItalicCommandRemovesImportedUnderscoreEmphasisMarkup() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        container.updateText("Make _italic_ text")
        container.textView.setSelectedRange(NSRange(location: 6, length: 6))

        NotificationCenter.default.post(name: .applyHiMarkdownEmphasis, object: nil)

        XCTAssertEqual(container.textView.string, "Make italic text")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 6))
    }

    @MainActor
    func testBoldCommandRemovesImportedUnderscoreStrongMarkupAtInsertionPoint() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        container.updateText("Make __bold__ text")
        container.textView.setSelectedRange(NSRange(location: 9, length: 0))

        NotificationCenter.default.post(name: .applyHiMarkdownStrong, object: nil)

        XCTAssertEqual(container.textView.string, "Make bold text")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 7, length: 0))
    }

    @MainActor
    func testItalicCommandRemovingImportedUnderscoreMarkupParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        let source = "Make _italic_ text"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 6, length: 6))

        NotificationCenter.default.post(name: .applyHiMarkdownEmphasis, object: nil)

        XCTAssertEqual(container.textView.string, "Make italic text")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, source)

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Make italic text")
    }

    @MainActor
    func testBoldCommandRemovingImportedUnderscoreMarkupParticipatesInUndoRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container

        let source = "Make __bold__ text"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 9, length: 0))

        NotificationCenter.default.post(name: .applyHiMarkdownStrong, object: nil)

        XCTAssertEqual(container.textView.string, "Make bold text")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, source)

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Make bold text")
    }

    @MainActor
    func testRenderingKeepsSourcePreservingImagePreviewInEditorStorage() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 320, height: 160)).write(to: imageURL)

        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        container.documentURL = directory.appendingPathComponent("note.md")
        let source = "Look ![Diagram](diagram.png) here."
        container.updateText(source)

        let imageLocation = (source as NSString).range(of: "Diagram").location
        let preview = try XCTUnwrap(container.textView.textStorage?.attribute(.hiMarkdownImagePreview, at: imageLocation, effectiveRange: nil) as? MarkdownImagePreview)

        XCTAssertEqual(container.textView.string, source)
        XCTAssertNil(container.textView.textStorage?.attribute(.attachment, at: imageLocation, effectiveRange: nil))
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 2.0, accuracy: 0.01)
    }

    @MainActor
    func testImportedImageFileEscapesMarkdownSensitiveAltText() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let sourceURL = directory.appendingPathComponent(#"Revenue [chart]\final.png"#)
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = directory.appendingPathComponent("note.md")
        container.updateText("Before  after")

        XCTAssertTrue(container.importImageFiles([sourceURL], at: 7))

        XCTAssertEqual(
            container.textView.string,
            #"Before ![Revenue \[chart\]\\final](assets/Revenue%20%5Bchart%5D%5Cfinal.png) after"#
        )
    }

    @MainActor
    func testImportingMultipleImageFilesUsesDocumentLineEnding() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let firstURL = directory.appendingPathComponent("first.png")
        let secondURL = directory.appendingPathComponent("second.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: firstURL)
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: secondURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = directory.appendingPathComponent("note.md")
        container.preferredLineEnding = .crlf
        container.updateText("Before\r\nAfter")

        XCTAssertTrue(container.importImageFiles([firstURL, secondURL], at: 8))

        XCTAssertEqual(
            container.textView.string,
            "Before\r\n![first](assets/first.png)\r\n![second](assets/second.png)After"
        )
    }

    @MainActor
    func testDroppedImageFileInUnsavedDocumentIsConsumedWithoutInsertingAbsolutePath() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let sourceURL = directory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = nil
        container.updateText("Before  after")

        XCTAssertEqual(
            DroppedImageFileHandling.decision(for: [sourceURL], documentURL: container.documentURL),
            .promptForSave
        )
        XCTAssertEqual(container.textView.string, "Before  after")
    }

    @MainActor
    func testPastedImageFileImportsIntoAssetsInsteadOfReferencingExternalPath() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        let externalDirectory = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)

        let sourceURL = externalDirectory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before  after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([sourceURL as NSURL])
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before ![diagram](assets/diagram.png) after")
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentDirectory.appendingPathComponent("assets/diagram.png").path))
    }

    @MainActor
    func testPastedImageFileReplacesSelectedText() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        let externalDirectory = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)

        let sourceURL = externalDirectory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before selected text after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 13))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([sourceURL as NSURL])
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before ![selected text](assets/diagram.png) after")
    }

    @MainActor
    func testPastedImageFileUsesSelectedTextAsAltTextWhenReplacingSelection() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        let externalDirectory = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)

        let sourceURL = externalDirectory.appendingPathComponent("diagram.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: sourceURL)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before architecture diagram after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 20))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([sourceURL as NSURL])
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before ![architecture diagram](assets/diagram.png) after")
    }

    @MainActor
    func testPastedImageDataUsesSelectedTextAsAltTextWhenReplacingSelection() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Before product screenshot after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 18))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)), forType: .png)
        container.textView.paste(nil)

        let prefix = "Before ![product screenshot](assets/pasted-"
        XCTAssertTrue(container.textView.string.hasPrefix(prefix), container.textView.string)
        XCTAssertTrue(container.textView.string.hasSuffix(".png) after"), container.textView.string)
    }

    @MainActor
    func testPastedImageDataConsumesWithoutChangingMultipleSelections() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        let source = "Before product screenshot and diagram after"
        let selections = [
            NSValue(range: NSRange(location: 7, length: 18)),
            NSValue(range: NSRange(location: 30, length: 7))
        ]
        container.updateText(source)
        container.textView.selectedRanges = selections

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)), forType: .png)

        XCTAssertTrue(container.importImageData(from: pasteboard))
        XCTAssertEqual(container.textView.string, source)
        XCTAssertEqual(container.textView.selectedRanges, selections)
    }

    @MainActor
    func testImportedImageDataUsesExplicitReplacementRangeInsteadOfCurrentSelection() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let documentDirectory = directory.appendingPathComponent("Document", isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)

        let container = MarkdownTextViewContainer()
        container.documentURL = documentDirectory.appendingPathComponent("note.md")
        container.updateText("Start drop target end")
        container.textView.setSelectedRange(NSRange(location: 0, length: 5))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)), forType: .png)

        XCTAssertTrue(container.importImageData(from: pasteboard, replacing: NSRange(location: 6, length: 11)))

        XCTAssertTrue(container.textView.string.hasPrefix("Start ![drop target](assets/pasted-"), container.textView.string)
        XCTAssertTrue(container.textView.string.hasSuffix(".png) end"), container.textView.string)
    }

    @MainActor
    func testImageOnlyClipboardPastesIntoUntitledDocument() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("Before  after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        pasteboard.setData(png, forType: .png)

        XCTAssertTrue(MarkdownTextView.pasteboardCanPasteImage(pasteboard))
        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(container.textView.string, "Before ![image](data:image/png;base64,\(png.base64EncodedString())) after")

        let reopened = MarkdownTextViewContainer()
        reopened.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        reopened.updateText(container.textView.string)
        let preview = try XCTUnwrap(reopened.textView.textStorage?.attribute(
            .hiMarkdownImagePreview, at: 9, effectiveRange: nil
        ) as? MarkdownImagePreview)
        XCTAssertEqual(preview.bounds.width / preview.bounds.height, 1.5, accuracy: 0.01)
    }

    @MainActor
    func testCopiedImageFilePastesIntoUntitledDocument() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("camera.png")
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        try png.write(to: file)
        let editor = makeMarkdownTextViewFocusedEditor()

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(pasteboard.writeObjects([file as NSURL]))

        XCTAssertTrue(MarkdownTextView.pasteboardCanPasteImage(pasteboard))
        XCTAssertTrue(editor.container.textView.pasteMarkdown(from: pasteboard))
        XCTAssertEqual(editor.container.textView.string, "![image](data:image/png;base64,\(png.base64EncodedString()))")
    }

    @MainActor
    func testPastingImageKeepsImageWhenSiblingFolderCannotBeWritten() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blockedParent = directory.appendingPathComponent("BlockedParent")
        try Data("not a directory".utf8).write(to: blockedParent)
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.documentURL = blockedParent.appendingPathComponent("note.md")
        container.updateText("Before selected text after")
        container.textView.setSelectedRange(NSRange(location: 7, length: 13))

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        pasteboard.setData(png, forType: .png)

        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
        let markup = "![selected text](data:image/png;base64,\(png.base64EncodedString()))"
        XCTAssertEqual(container.textView.string, "Before \(markup) after")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 7 + markup.utf16.count, length: 0))
    }

    @MainActor
    func testJPEGClipboardPasteCreatesAnImageFileUsingItsActualType() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.documentURL = directory.appendingPathComponent("note.md")

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
        let jpeg = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [:]))
        pasteboard.setData(jpeg, forType: NSPasteboard.PasteboardType("public.jpeg"))

        XCTAssertTrue(MarkdownTextView.pasteboardCarriesImageData(pasteboard))
        XCTAssertTrue(container.textView.pasteMarkdown(from: pasteboard))
        let assets = directory.appendingPathComponent("assets")
        let images = try FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil)
        let image = try XCTUnwrap(images.first)
        XCTAssertEqual(try Data(contentsOf: image), jpeg)
        XCTAssertTrue(["jpeg", "jpg"].contains(image.pathExtension))
        XCTAssertTrue(container.textView.string.hasSuffix("(assets/\(image.lastPathComponent))"))
    }

    @MainActor
    func testResizeRecomputesSourcePreservingImagePreviewWidth() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let imageURL = directory.appendingPathComponent("wide.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 1000, height: 500)).write(to: imageURL)

        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 300, height: 480)
        container.documentURL = directory.appendingPathComponent("note.md")
        let source = "Look ![Wide](wide.png)"
        container.updateText(source)

        let imageLocation = (source as NSString).range(of: "Wide").location
        let narrowPreview = try XCTUnwrap(container.textView.textStorage?.attribute(.hiMarkdownImagePreview, at: imageLocation, effectiveRange: nil) as? MarkdownImagePreview)

        container.setFrameSize(NSSize(width: 900, height: 480))
        // setFrameSize defers the re-style to keep sidebar-collapse animation
        // smooth; flush it synchronously so the test reads the post-resize
        // image preview attribute.
        container.applyMarkdownRendering(preservingSelection: true)

        let widePreview = try XCTUnwrap(container.textView.textStorage?.attribute(.hiMarkdownImagePreview, at: imageLocation, effectiveRange: nil) as? MarkdownImagePreview)

        XCTAssertLessThan(narrowPreview.bounds.width, widePreview.bounds.width)
        // Image previews fit the text COLUMN (view width minus the centered
        // column inset), not the full view width: the elastic wide column is
        // ~758.64pt here, so the preview caps at ~678.64pt after the fit margin.
        XCTAssertEqual(narrowPreview.bounds.width, 132, accuracy: 0.01)
        XCTAssertEqual(widePreview.bounds.width, 678.64, accuracy: 0.01)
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
        XCTAssertEqual(storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor, NSColor.clear)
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
        XCTAssertEqual(storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor, NSColor.clear)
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
        XCTAssertNotEqual(storage.attribute(.foregroundColor, at: bodyRange.location, effectiveRange: nil) as? NSColor, NSColor.clear)
    }

    @MainActor
    func testImagePreviewDrawingRangeIsLimitedToDirtyRect() {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        let source = (0..<400)
            .map { "Paragraph \($0) with enough text to wrap and occupy real layout space." }
            .joined(separator: "\n")
        container.updateText(source)
        container.textView.layoutManager?.ensureLayout(for: container.textView.textContainer!)

        let visibleRange = try! XCTUnwrap(container.textView.imagePreviewCharacterRange(
            for: NSRect(x: 0, y: 0, width: 640, height: 180)
        ))

        XCTAssertLessThan(visibleRange.length, (source as NSString).length)
        XCTAssertLessThan(visibleRange.upperBound, (source as NSString).length)
    }

    @MainActor
    func testRenderableGlyphRangeRejectsInvalidRangesAndClampsOverlongRanges() {
        let container = MarkdownTextViewContainer()
        container.updateText("Alpha\nBeta\n")
        container.textView.layoutManager?.ensureLayout(for: container.textView.textContainer!)

        XCTAssertNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: NSNotFound, length: 1)))
        XCTAssertNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: 0, length: 0)))
        XCTAssertNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: 100, length: 1)))
        XCTAssertNotNil(container.textView.renderableGlyphRange(forCharacterRange: NSRange(location: 2, length: 200)))
    }

    @MainActor
    func testRenderSettingsUpdateEditorTypography() {
        let container = MarkdownTextViewContainer()
        container.renderSettings = EditorRenderSettings(bodyFontSize: 21, lineHeightMultiple: 1.4)
        container.updateText("Plain paragraph")

        let font = try! XCTUnwrap(container.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let paragraph = try! XCTUnwrap(container.textView.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)

        XCTAssertEqual(font.pointSize, 21)
        XCTAssertEqual(paragraph.lineHeightMultiple, 1.4, accuracy: 0.001)
    }

    @MainActor
    func testRenderingSkipsUnchangedSnapshot() {
        let container = MarkdownTextViewContainer()
        container.updateText("Plain paragraph")
        let testKey = NSAttributedString.Key("HiMarkdownRenderSkipTest")
        container.textView.textStorage?.addAttribute(testKey, value: "preserved", range: NSRange(location: 0, length: 1))

        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.textStorage?.attribute(testKey, at: 0, effectiveRange: nil) as? String, "preserved")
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

    @MainActor
    func testExternalTextUpdateClampsSelectionToNewDocumentLength() {
        let container = MarkdownTextViewContainer()
        container.updateText("A much longer document")
        container.textView.setSelectedRange(NSRange(location: 9, length: 12))

        container.updateText("Short")

        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

}

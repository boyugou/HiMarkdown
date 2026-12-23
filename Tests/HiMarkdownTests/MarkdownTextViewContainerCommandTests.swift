import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewContainerCommandTests: XCTestCase {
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
        XCTAssertEqual(
            codeBlockItem.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask),
            [.command, .option]
        )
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

        container.textView.setSelectedRange(NSRange(
            location: (source as NSString).range(of: "Task body").location,
            length: 0
        ))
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

        XCTAssertEqual(container.textView.string, "Intro\n\n---\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 11, length: 0))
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
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [],
            backing: .buffered,
            defer: false
        )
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
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [],
            backing: .buffered,
            defer: false
        )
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
            "Intro\r\n\r\n| Header 1 | Header 2 | Header 3 |\r\n| -------- | -------- | -------- |\r\n"
                + "| Cell     | Cell     | Cell     |\r\n\r\nOutro"
        )
        // Caret lands just before the frozen-presentation table; the "Header 1"
        // placeholder is selected in the opened cell editor, not the document.
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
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
        container.textView.setSelectedRange(NSRange(
            location: (source as NSString).range(of: "docs").location,
            length: 0
        ))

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
        container.textView.setSelectedRange(NSRange(
            location: (source as NSString).range(of: "docs").upperBound,
            length: 0
        ))

        container.openCurrentLink()

        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://example.com/docs"])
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
}

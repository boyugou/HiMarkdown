import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewCodeFenceReturnTests: XCTestCase {
    @MainActor
    func testReturnCommandExitsEmptyFencedCodeBlock() {
        let container = MarkdownTextViewContainer()
        container.updateText("```\n\n```")
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        XCTAssertTrue(container.applyReturnEdit(in: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, "```\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    @MainActor
    func testReturnCommandClosesAndExitsUnclosedFencedCodeBlock() {
        let container = MarkdownTextViewContainer()
        container.updateText("```\n\n")
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        XCTAssertTrue(container.applyReturnEdit(in: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, "```\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    @MainActor
    func testReturnCommandClosingFenceRecordsRenderInvalidation() {
        let container = MarkdownTextViewContainer()
        container.updateText("Intro\n```\ncode\n\n")
        container.textView.setSelectedRange(NSRange(location: 15, length: 0))

        XCTAssertTrue(container.applyReturnEdit(in: container.textView.selectedRange()))

        XCTAssertEqual(container.textView.string, "Intro\n```\ncode\n\n```\n")
        XCTAssertNotNil(container.pendingReparseRange)
        XCTAssertEqual(container.pendingReparseRange?.location, 6)
    }

    @MainActor
    func testInsertNewlineCommandClosesAndExitsUnclosedFencedCodeBlockAfterBlankLine() {
        let container = MarkdownTextViewContainer()
        var source = "```\ncode"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertFalse(coordinator.textView(container.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        container.textView.insertText("\n", replacementRange: container.textView.selectedRange())
        container.textView.setSelectedRange(NSRange(location: (container.textView.string as NSString).length, length: 0))

        XCTAssertTrue(coordinator.textView(container.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(container.textView.string, "```\ncode\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 13, length: 0))
    }

    @MainActor
    func testInsertNewlineCommandExitsFenceWhenPressedRepeatedly() {
        let container = MarkdownTextViewContainer()
        var source = ""
        container.updateText(source)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertTrue(coordinator.textView(container.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        XCTAssertEqual(container.textView.string, "```\n\n```")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 4, length: 0))

        XCTAssertTrue(coordinator.textView(container.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertEqual(container.textView.string, "```\n\n```\n")
        XCTAssertEqual(source, "```\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    @MainActor
    func testInsertNewlineIgnoringFieldEditorClosesAndExitsUnclosedFencedCodeBlockAfterBlankLine() {
        let container = MarkdownTextViewContainer()
        var source = "```\ncode\n"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string, "```\ncode\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 13, length: 0))
    }

    @MainActor
    func testInsertNewlineIgnoringFieldEditorExitsExistingFencedCodeBlockAfterBlankLine() {
        let container = MarkdownTextViewContainer()
        var source = "```\ncode\n\n```"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 9, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string, "```\ncode\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 14, length: 0))
    }

    @MainActor
    func testInsertNewlineIgnoringFieldEditorFinishesCodeFenceAtEOFOnNewLine() {
        let container = MarkdownTextViewContainer()
        var source = "```swift\nlet value = 1\n```"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 12, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string, "```swift\nlet value = 1\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 27, length: 0))
    }

    @MainActor
    func testInsertNewlineIgnoringFieldEditorFinishesMathBlockAtEOFOnNewLine() {
        let container = MarkdownTextViewContainer()
        var source = "$$\nE = mc^2\n$$"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            doCommandBy: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
        ))
        XCTAssertEqual(container.textView.string, "$$\nE = mc^2\n$$\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 15, length: 0))
    }

    @MainActor
    func testShouldChangeNewlineClosesAndExitsUnclosedFenceAfterBlankLine() {
        let container = MarkdownTextViewContainer()
        var source = "```\ncode"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.textView.insertText("\n", replacementRange: container.textView.selectedRange())
        container.textView.setSelectedRange(NSRange(location: (container.textView.string as NSString).length, length: 0))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        XCTAssertEqual(container.textView.string, "```\ncode\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 13, length: 0))
    }

    @MainActor
    func testTypingFenceThenPressingReturnTwiceClosesAndExitsFence() {
        let container = MarkdownTextViewContainer()
        var source = ""
        container.updateText(source)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        container.textView.insertText("```", replacementRange: container.textView.selectedRange())
        container.textView.setSelectedRange(NSRange(location: 3, length: 0))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        XCTAssertEqual(container.textView.string, "```\n\n```")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 4, length: 0))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        XCTAssertEqual(container.textView.string, "```\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    @MainActor
    func testTypingFenceBackticksAtLineStartDoesNotAutoPairInlineCode() {
        let container = MarkdownTextViewContainer()
        container.updateText("")

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "```")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 3, length: 0))
    }

    @MainActor
    func testTypingBacktickInsideFencedCodeBlockInsertsLiteralBacktickOnly() {
        let container = MarkdownTextViewContainer()
        container.updateText("```\n123\n```")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "```\n123`\n```")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 8, length: 0))
    }

    @MainActor
    func testTypingFenceBackticksThenReturnTwiceClosesAndExitsFence() {
        let container = MarkdownTextViewContainer()
        var source = ""
        container.updateText(source)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        XCTAssertEqual(container.textView.string, "```\n\n```")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 4, length: 0))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        XCTAssertEqual(container.textView.string, "```\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    @MainActor
    func testTypingFenceBackticksThenReturnTwiceCanRenderAfterExit() {
        let container = MarkdownTextViewContainer()
        var source = ""
        container.updateText(source)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 9, length: 0))
    }

    @MainActor
    func testTypingFenceBackticksThenReturnThreeTimesContinuesOutsideFence() {
        let container = MarkdownTextViewContainer()
        var source = ""
        container.updateText(source)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.textView.insertText("\n", replacementRange: container.textView.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```\n\n```\n\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 10, length: 0))
    }

    @MainActor
    func testTypingFenceBackticksThenMultipleReturnsWithDelegateSyncExitsFence() {
        let container = MarkdownTextViewContainer()
        var source = ""
        container.updateText(source)
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.textView.insertText("\n", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))

        XCTAssertEqual(container.textView.string, "```\n\n```\n\n")
        XCTAssertEqual(source, "```\n\n```\n\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 10, length: 0))
    }

    @MainActor
    func testNativeInsertNewlineCommandExitsFenceWhenPressedRepeatedly() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")

        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())
        container.textView.insertText("`", replacementRange: container.textView.selectedRange())

        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```\n\n```\n\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 10, length: 0))
    }

    @MainActor
    func testNativeInsertNewlineCommandExitsLanguageFenceAfterRenderPasses() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")

        container.textView.insertText("```swift", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.insertText("let value = 1", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```swift\nlet value = 1\n\n```\n\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 29, length: 0))
    }

    @MainActor
    func testNativeTypingCodeFenceContentThenRepeatedReturnsLeavesCaretOutsideCodeBlockPanel() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")

        container.textView.insertText("```", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.insertText("12323", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```\n12323\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 15, length: 0))
        XCTAssertNil(
            container.textView.textStorage?.attribute(
                .hiMarkdownCodeBlock,
                at: 14,
                effectiveRange: nil
            )
        )
    }

    @MainActor
    func testNativeTypingBacktickInsideCodeFenceThenRepeatedReturnsStillExitsFence() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")

        container.textView.insertText("```", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.insertText("12323", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertText("123`", replacementRange: container.textView.selectedRange())
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```\n12323\n123`\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 20, length: 0))
        XCTAssertNil(
            container.textView.textStorage?.attribute(
                .hiMarkdownCodeBlock,
                at: 19,
                effectiveRange: nil
            )
        )
    }

    @MainActor
    func testNativeInsertNewlineIgnoringFieldEditorExitsFenceWhenCalledDirectly() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")

        container.textView.insertText("```swift", replacementRange: container.textView.selectedRange())
        container.textView.insertNewlineIgnoringFieldEditor(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.insertText("let value = 1", replacementRange: container.textView.selectedRange())
        container.textView.insertNewlineIgnoringFieldEditor(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewlineIgnoringFieldEditor(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewlineIgnoringFieldEditor(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```swift\nlet value = 1\n\n```\n\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 29, length: 0))
    }

    @MainActor
    func testNativeInsertNewlineWithCoordinatorDelegateExitsLanguageFenceAfterRenderPasses() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { source },
            set: { source = $0 }
        ))
        container.textView.delegate = coordinator
        container.updateText(source)

        container.textView.insertText("```swift", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)

        container.textView.insertText("let value = 1", replacementRange: container.textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.textView.insertNewline(nil)
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.insertNewline(nil)
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: container.textView))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```swift\nlet value = 1\n\n```\n\n")
        XCTAssertEqual(source, "```swift\nlet value = 1\n\n```\n\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 29, length: 0))
    }

    @MainActor
    func testReturnOnBlankLineBeforeExistingClosingFenceExitsAfterRender() {
        let container = MarkdownTextViewContainer()
        var source = "```\ncode\n```"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 8, length: 0))
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { source = $0 }
        ))

        XCTAssertTrue(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.textView.insertText("\n", replacementRange: container.textView.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertFalse(coordinator.textView(
            container.textView,
            shouldChangeTextIn: container.textView.selectedRange(),
            replacementString: "\n"
        ))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "```\ncode\n\n```\n")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 14, length: 0))
    }

    func testShouldEnterBodyAfterFenceCompletionOnlyForReturnInFenceInfoString() {
        let ret = NSTextMovement.return.rawValue
        let tab = NSTextMovement.tab.rawValue
        // Return accepting a fence language → drop into the body.
        XCTAssertTrue(MarkdownTextView.shouldEnterBodyAfterFenceCompletion(
            movement: ret, isFinal: true, caretInFenceInfoString: true))
        // Tab (or any non-Return movement) accepts without a newline.
        XCTAssertFalse(MarkdownTextView.shouldEnterBodyAfterFenceCompletion(
            movement: tab, isFinal: true, caretInFenceInfoString: true))
        // An emoji / prose completion (not a fence info-string) keeps accept-only.
        XCTAssertFalse(MarkdownTextView.shouldEnterBodyAfterFenceCompletion(
            movement: ret, isFinal: true, caretInFenceInfoString: false))
        // Arrow-key navigation through the list (not final) never newlines.
        XCTAssertFalse(MarkdownTextView.shouldEnterBodyAfterFenceCompletion(
            movement: ret, isFinal: false, caretInFenceInfoString: true))
    }

    @MainActor
    func testReturnAcceptingFenceLanguageCompletionDropsIntoCodeBody() {
        // Regression: the auto-shown language completion panel swallowed the
        // Return after ```` ```swift ````, stranding the caret on the fence line so
        // the next keystrokes appended to the info string (`swiftlet x = 1`).
        // Accepting via Return must also move into the code body.
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")

        container.textView.insertText("```swift", replacementRange: container.textView.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)

        // Drive the same path the visible completion panel uses to accept "swift"
        // with the Return key.
        container.textView.insertCompletion(
            "swift",
            forPartialWordRange: NSRange(location: 3, length: 5),
            movement: NSTextMovement.return.rawValue,
            isFinal: true
        )
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(
            container.textView.string.hasPrefix("```swift\n"),
            "Expected a newline right after the language; got \(container.textView.string.debugDescription)"
        )
        XCTAssertGreaterThan(
            container.textView.selectedRange().location, 8,
            "Caret should have moved off the fence info-string line into the body"
        )
        XCTAssertNil(
            CodeFenceLanguageCompletion.infoStringContext(
                in: container.textView.string,
                caretLocation: container.textView.selectedRange().location
            ),
            "Caret should no longer sit in the fence info-string"
        )
    }

    @MainActor
    func testStructuredEditNewlineDoesNotReenterReturnCommandHandling() {
        let container = MarkdownTextViewContainer()
        container.updateText("- ")
        container.isApplyingStructuredEdit = true
        defer {
            container.isApplyingStructuredEdit = false
        }
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { container.textView.string },
            set: { _ in }
        ))

        let shouldAllowNativeChange = coordinator.textView(
            container.textView,
            shouldChangeTextIn: NSRange(location: 2, length: 0),
            replacementString: "\n"
        )

        XCTAssertTrue(shouldAllowNativeChange)
        XCTAssertEqual(container.textView.string, "- ")
    }
}

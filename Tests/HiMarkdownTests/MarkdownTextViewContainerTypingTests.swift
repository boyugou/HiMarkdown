import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTextViewContainerTypingTests: XCTestCase {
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
            let expected = (source as NSString).replacingCharacters(
                in: NSRange(location: location - 1, length: 1),
                with: ""
            )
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
        overridePreference(EditorPreferences.smartPunctuationKey, with: false)
        let container = MarkdownTextViewContainer()
        container.updateText("Say hello")
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        container.textView.insertText("\"", replacementRange: container.textView.selectedRange())

        XCTAssertEqual(container.textView.string, "Say \"\"hello")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    @MainActor
    func testTypingSingleQuoteInsertsPairedQuotes() {
        overridePreference(EditorPreferences.smartPunctuationKey, with: false)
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
        overridePreference(EditorPreferences.smartPunctuationKey, with: false)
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
}

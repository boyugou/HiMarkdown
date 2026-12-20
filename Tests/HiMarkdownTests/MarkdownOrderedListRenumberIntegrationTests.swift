import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// End-to-end ordered-list renumbering through the real editing flow: a Return
/// or indent both edits structure and renumbers the disturbed run, leaving the
/// caret on the new item, all as a single undo step.
@MainActor
final class MarkdownOrderedListRenumberIntegrationTests: XCTestCase {
    func testIndentingMiddleBulletKeepsTypingInThatItem() {
        let cases: [(String, MarkdownBlockIndentationDirection, String)] = [
            ("- One\n- Two\n- Three", .indent, "- One\n  - Twox\n- Three"),
            ("- [ ] One\n- [ ] Two\n- [ ] Three", .indent, "- [ ] One\n  - [ ] Twox\n- [ ] Three"),
            ("- One\n  - Two\n  - Three", .outdent, "- One\n- Twox\n  - Three")
        ]
        for (initial, direction, expected) in cases {
            let editor = makeMarkdownTextViewFocusedEditor()
            var source = initial
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
            editor.container.textView.delegate = coordinator
            editor.container.updateText(source)
            editor.container.applyMarkdownRendering(preservingSelection: false)
            let end = NSMaxRange((source as NSString).range(of: "Two"))
            editor.container.textView.setSelectedRange(NSRange(location: end, length: 0))

            XCTAssertTrue(editor.container.applyIndentationEdit(direction))
            editor.container.textView.insertText("x", replacementRange: editor.container.textView.selectedRange())
            XCTAssertEqual(editor.container.textView.string, expected)
            withExtendedLifetime(coordinator) {}
        }
    }

    func testTabUsesRealOrderedListIndentAndStopsWithoutAnotherParent() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        var source = "99. One\n100. Two\n101. Three"
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        view.setSelectedRange(NSRange(location: (source as NSString).range(of: "Two").upperBound, length: 0))
        view.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(source, "99. One\n    1. Two\n100. Three")
        view.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(source, "99. One\n    1. Two\n100. Three")
        view.insertText("x", replacementRange: view.selectedRange())
        XCTAssertEqual(source, "99. One\n    1. Twox\n100. Three")
    }

    func testIndentKeepsAnOrderedListSelectionWhileRenumbering() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let before = "99. First\n100. Second\n101. Third\n102. Fourth"
        let expected = "99. First\n    1. Second\n    2. Third\n100. Fourth"
        container.updateText(before)
        let source = before as NSString
        view.setSelectedRange(NSUnionRange(source.range(of: "Second"), source.range(of: "Third")))
        XCTAssertTrue(container.applyIndentationEdit(.indent))
        XCTAssertEqual(view.string, expected)
        let edited = expected as NSString
        XCTAssertEqual(view.selectedRange(), NSUnionRange(edited.range(of: "Second"), edited.range(of: "Third")))
    }

    func testReturnMidListRenumbersFollowingItemsAndPlacesCaret() {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("1. a\n2. b\n3. c")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        editor.container.textView.setSelectedRange(NSRange(location: 4, length: 0)) // end of "1. a"

        editor.container.textView.insertNewline(nil)

        XCTAssertEqual(
            editor.container.textView.string,
            "1. a\n2. \n3. b\n4. c",
            "the new item is 2., and b/c renumber to 3./4."
        )
        XCTAssertEqual(
            editor.container.textView.selectedRange(),
            NSRange(location: 8, length: 0),
            "caret sits after the new `2. ` marker"
        )
    }

    func testReturnMidListIsASingleUndo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("1. a\n2. b")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        editor.container.textView.setSelectedRange(NSRange(location: 4, length: 0))

        editor.container.textView.insertNewline(nil)
        XCTAssertEqual(editor.container.textView.string, "1. a\n2. \n3. b")

        editor.container.undoManager?.undo()
        XCTAssertEqual(
            editor.container.textView.string,
            "1. a\n2. b",
            "one undo reverts both the inserted item and the renumber"
        )
    }

    func testReturnUndoAndRedoPublishOnlyTheirFinalSourceAndSelection() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let before = "8. First\n9. Second\n10. Third"
        let after = "8. First\n9. \n10. Second\n11. Third"
        let originalCaret = NSRange(location: (before as NSString).range(of: "First").upperBound, length: 0)
        let nextCaret = NSRange(location: originalCaret.location + 4, length: 0)
        var source = before
        var published: [String] = []
        var selections: [NSRange] = []
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: {
            source = $0
            published.append($0)
            selections.append(view.selectedRange())
        }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: false)
        view.setSelectedRange(originalCaret)
        let undoManager = try XCTUnwrap(container.undoManager)
        var reportedLocations: [Int] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .hiMarkdownSelectionDidChange,
            object: view,
            queue: nil
        ) { note in
            if let location = (note.userInfo?[SelectionNotificationKey.location] as? NSNumber)?.intValue {
                MainActor.assumeIsolated { reportedLocations.append(location) }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        view.insertNewline(nil)
        XCTAssertEqual(published, [after])
        XCTAssertEqual(selections, [nextCaret])
        XCTAssertEqual(reportedLocations, [nextCaret.location])

        published.removeAll()
        selections.removeAll()
        reportedLocations.removeAll()
        undoManager.undo()
        XCTAssertEqual(view.string, before)
        XCTAssertEqual(published, [before])
        XCTAssertEqual(selections, [originalCaret])
        XCTAssertEqual(reportedLocations, [originalCaret.location])

        published.removeAll()
        selections.removeAll()
        reportedLocations.removeAll()
        undoManager.redo()
        XCTAssertEqual(view.string, after)
        XCTAssertEqual(published, [after])
        XCTAssertEqual(selections, [nextCaret])
        XCTAssertEqual(reportedLocations, [nextCaret.location])
    }

    func testReturnPreservesAuthoredNumbersInOtherRunsThroughUndoAndRedo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let before = "7. earlier\n19. later\n\n# Section\n\n1. 📝\n2. b\n\nParagraph\n\n10. c\n42. d"
        let after = before.replacingOccurrences(of: "1. 📝\n2. b", with: "1. 📝\n2. \n3. b")
        container.updateText(before)
        container.applyMarkdownRendering(preservingSelection: false)
        let caret = NSRange(location: (before as NSString).range(of: "📝").upperBound, length: 0)
        let advancedCaret = NSRange(location: caret.location + 4, length: 0)
        view.setSelectedRange(caret)

        view.insertNewline(nil)
        XCTAssertEqual(view.string, after)
        XCTAssertEqual(view.selectedRange(), advancedCaret)

        container.undoManager?.undo()
        XCTAssertEqual(view.string, before)
        XCTAssertEqual(view.selectedRange(), caret)

        container.undoManager?.redo()
        XCTAssertEqual(view.string, after)
        XCTAssertEqual(view.selectedRange(), advancedCaret)
    }

    func testReturnInNestedListPreservesOuterNumbers() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "1. Parent\n   1. child\n   2. sibling\n42. Another parent"
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: false)
        let caret = NSRange(location: (source as NSString).range(of: "child").upperBound, length: 0)
        container.textView.setSelectedRange(caret)

        container.textView.insertNewline(nil)

        XCTAssertEqual(container.textView.string, "1. Parent\n   1. child\n   2. \n   3. sibling\n42. Another parent")
    }

    func testTopLevelQuotedListSeparatesUnquotedRuns() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "1. first\n2. second\n\n> 1. citation\n> 2. source\n\n10. appendix\n42. reference"
        container.updateText(source)
        let caret = NSRange(location: (source as NSString).range(of: "first").upperBound, length: 0)
        container.textView.setSelectedRange(caret)

        container.textView.insertNewline(nil)

        XCTAssertEqual(
            container.textView.string,
            "1. first\n2. \n3. second\n\n> 1. citation\n> 2. source\n\n10. appendix\n42. reference"
        )
    }

    func testIndentedQuoteStaysInTheParentList() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "1. first\n   > 1. citation\n   > 2. source\n2. second"
        container.updateText(source)
        let caret = NSRange(location: (source as NSString).range(of: "first").upperBound, length: 0)
        container.textView.setSelectedRange(caret)

        container.textView.insertNewline(nil)

        XCTAssertEqual(container.textView.string, "1. first\n2. \n   > 1. citation\n   > 2. source\n3. second")
    }

    func testIndentRenumbersOuterRun() {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("1. a\n2. b\n3. c")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        // Select the whole second line ("2. b") and run the Increase-Indent command.
        let line2 = ("1. a\n2. b\n3. c" as NSString).range(of: "2. b")
        editor.container.textView.setSelectedRange(line2)

        XCTAssertTrue(editor.container.applyIndentationEdit(.indent))

        let text = editor.container.textView.string
        XCTAssertTrue(text.hasPrefix("1. a\n"), "first item unchanged")
        XCTAssertTrue(text.hasSuffix("2. c"), "after b is nested, c renumbers to 2. — got: \(text)")
    }

    func testDeleteLineRenumbersRemaining() {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("1. a\n2. b\n3. c")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        editor.container.textView.setSelectedRange(("1. a\n2. b\n3. c" as NSString).range(of: "2. b"))

        editor.container.deleteCurrentLine()

        XCTAssertEqual(
            editor.container.textView.string,
            "1. a\n2. c",
            "deleting item 2 renumbers c from 3 to 2"
        )
    }

    func testDeletingFirstItemKeepsTheAuthoredStartAndSelection() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let source = "9. First\n10. Second\n    - Child\n11. Third"
        let expected = "9. Second\n   - Child\n10. Third"
        container.updateText(source)
        let selection = NSRange(location: (source as NSString).range(of: "First").location, length: 0)
        view.setSelectedRange(selection)

        container.deleteCurrentLine()

        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), selection)
        container.undoManager?.undo()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), selection)
        container.undoManager?.redo()
        view.insertText("Ready: ", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, "9. Ready: Second\n   - Child\n10. Third")
    }

    func testMovingFirstItemInTwoItemListKeepsItsStart() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let source = "9. First\r\n10. Second"
        let expected = "9. Second\r\n10. First"
        container.updateText(source)
        let selection = (source as NSString).range(of: "First")
        let moved = (expected as NSString).range(of: "First")
        view.setSelectedRange(selection)

        container.moveCurrentLineDown()

        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), moved)
        container.undoManager?.undo()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), selection)
        container.undoManager?.redo()
        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), moved)
    }

    func testSortingAWholeOrderedRunKeepsItsAuthoredStart() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "7) First\n8) Second\n9) Third"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: (source as NSString).length))

        container.sortSelectedLinesDescending()

        XCTAssertEqual(container.textView.string, "7) Third\n8) Second\n9) First")
    }

    func testSourceModeLineCommandsKeepLiteralListMarkers() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let source = "7. First\n8. Second\n9. Third"
        container.sourceCodeMode = true
        container.updateText(source)
        view.setSelectedRange((source as NSString).range(of: "First"))

        container.moveCurrentLineDown()
        XCTAssertEqual(view.string, "8. Second\n7. First\n9. Third")

        container.duplicateCurrentLine()
        XCTAssertEqual(view.string, "8. Second\n7. First\n7. First\n9. Third")

        view.setSelectedRange(NSRange(location: 0, length: 0))
        container.deleteCurrentLine()
        XCTAssertEqual(view.string, "7. First\n7. First\n9. Third")

        view.setSelectedRange(NSRange(location: 0, length: (view.string as NSString).length))
        container.sortSelectedLinesDescending()
        XCTAssertEqual(view.string, "9. Third\n7. First\n7. First")
    }

    func testSplittingAListKeepsTheNumberAtTheStartOfTheNewRun() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "7. First\n8. Second\n9. Third\n10. Fourth"
        container.updateText(source)
        let caret = (source as NSString).range(of: "Second").location
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))

        XCTAssertTrue(container.applyListMarkerBackspaceEdit())

        XCTAssertEqual(container.textView.string, "7. First\n\nSecond\n9. Third\n10. Fourth")
    }

    func testDeletingAnItemRepairsItsSurvivingSiblingsAcrossBlankLines() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "1. first\r\n\r\n2. middle\r\n\r\n3. last\r\n\r\n# Other\r\n\r\n9. authored\r\n25. authored too"
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "middle"))

        container.deleteCurrentLine()

        XCTAssertEqual(
            container.textView.string,
            "1. first\r\n\r\n\r\n2. last\r\n\r\n# Other\r\n\r\n9. authored\r\n25. authored too"
        )
    }

    func testDeletingAdjacentProsePreservesAuthoredListNumbers() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Paragraph\n10. first\n42. second"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        container.deleteCurrentLine()

        XCTAssertEqual(container.textView.string, "10. first\n42. second")
    }

    func testMoveLineDownRenumbersToVisualOrder() {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("1. a\n2. b\n3. c")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        editor.container.textView.setSelectedRange(("1. a\n2. b\n3. c" as NSString).range(of: "2. b"))

        editor.container.moveCurrentLineDown()

        XCTAssertEqual(
            editor.container.textView.string,
            "1. a\n2. c\n3. b",
            "moving b below c renumbers markers to match the new visual order"
        )
    }

    func testOutdentRenumbersJoinedRun() {
        // b is nested; outdenting it back to the top level makes it item 2, so the
        // existing top-level c must renumber from 2 to 3.
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("1. a\n  2. b\n2. c")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        let nested = ("1. a\n  2. b\n2. c" as NSString).range(of: "2. b")
        editor.container.textView.setSelectedRange(nested)

        XCTAssertTrue(editor.container.applyIndentationEdit(.outdent))

        XCTAssertEqual(
            editor.container.textView.string,
            "1. a\n2. b\n3. c",
            "outdented b becomes item 2 and c renumbers to 3"
        )
    }
}

extension MarkdownOrderedListRenumberIntegrationTests {
    @MainActor
    func testReturnInsideAQuotedOrderedListRenumbersAsOneUndo() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "> 1. one\n> 2. two\n"
        container.updateText(source)
        let caret = (source as NSString).range(of: "one").location + 3
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))

        XCTAssertTrue(container.applyReturnEdit(in: NSRange(location: caret, length: 0)))
        XCTAssertEqual(container.textView.string, "> 1. one\n> 2. \n> 3. two\n")

        container.textView.undoManager?.undo()
        XCTAssertEqual(container.textView.string, source, "the continuation and renumber undo as one step")
    }
}

import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownOutlineMoveInteractionTests: XCTestCase {
    func testOutlineSectionMoveKeepsTypingInTheRelocatedBody() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let doc = """
        # Journal

        ## Arrival

        ARRIVAL-🧭.

        ### Setup

        SETUP-BODY.

        ## Departure

        DEPARTURE-BODY.
        """
        container.updateText(doc)
        view.setSelectedRange(NSRange(location: NSMaxRange((doc as NSString).range(of: "ARRIVAL-🧭.")), length: 0))
        let arrival = MarkdownOutline.items(for: doc).first { $0.title == "Arrival" }!
        container.handleMoveSectionDown(outlineMoveNotification(
            .moveHiMarkdownSectionDown,
            heading: arrival,
            window: editor.window
        ))

        let moved = view.string
        XCTAssertLessThan(
            (moved as NSString).range(of: "## Departure").location,
            (moved as NSString).range(of: "## Arrival").location
        )
        XCTAssertEqual(
            view.selectedRange(),
            NSRange(location: NSMaxRange((moved as NSString).range(of: "ARRIVAL-🧭.")), length: 0)
        )
        view.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, moved.replacingOccurrences(of: "ARRIVAL-🧭.", with: "ARRIVAL-🧭.z"))
        XCTAssertEqual(
            MarkdownOutline.items(for: view.string).map(\.title),
            ["Journal", "Departure", "Arrival", "Setup"]
        )
    }

    func testOutlineSectionMoveKeepsAppendixCaretWhenTheSwapChangesLength() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let original = "# Journal\n\n## First\n\nFIRST.\n\n\n\n## Second\n\nSECOND.\n\n# Appendix\n\nAPPENDIX."
        container.updateText(original)
        view.setSelectedRange(NSRange(location: (original as NSString).length, length: 0))
        let second = try XCTUnwrap(MarkdownOutline.items(for: original).first { $0.title == "Second" })

        container.handleMoveSectionUp(outlineMoveNotification(
            .moveHiMarkdownSectionUp,
            heading: second,
            window: editor.window
        ))

        let reordered = view.string
        XCTAssertLessThan(reordered.utf16.count, original.utf16.count)
        XCTAssertEqual(view.selectedRange(), NSRange(location: reordered.utf16.count, length: 0))
        view.insertText("q", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, reordered + "q")
    }

    private func outlineMoveNotification(
        _ name: Notification.Name,
        heading: MarkdownOutlineItem,
        window: NSWindow
    ) -> Notification {
        Notification(name: name, object: window, userInfo: [OutlineMoveNotificationKey.heading: heading])
    }

    func testOutlineSectionMoveOnlyChangesTheDocumentInItsOwnWindow() throws {
        let target = makeMarkdownTextViewFocusedEditor()
        let other = makeMarkdownTextViewFocusedEditor()
        let source = "# Arrival\n\nFirst\n\n# Departure\n\nSecond"
        target.container.updateText(source)
        other.container.updateText(source)
        let heading = try XCTUnwrap(MarkdownOutline.items(for: source).first)

        NotificationCenter.default.post(outlineMoveNotification(
            .moveHiMarkdownSectionDown,
            heading: heading,
            window: target.window
        ))

        XCTAssertTrue(target.container.textView.string.hasPrefix("# Departure"))
        XCTAssertEqual(other.container.textView.string, source)
    }

    func testOutlineSectionMoveRevealsTheRelocatedCaretAndReturnsEditorFocus() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let original = "# Short\n\nBODY.\n\n# Long\n\n" + String(repeating: "A separate paragraph.\n\n", count: 36)
        container.updateText(original)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let originalCaret = NSMaxRange((original as NSString).range(of: "BODY."))
        view.setSelectedRange(NSRange(location: originalCaret, length: 0))
        view.scrollRangeToVisible(view.selectedRange())

        let search = NSSearchField(frame: NSRect(x: 0, y: 0, width: 180, height: 22))
        container.addSubview(search)
        XCTAssertTrue(editor.window.makeFirstResponder(search))
        XCTAssertFalse(editor.window.firstResponder === view)
        let heading = try XCTUnwrap(MarkdownOutline.items(for: original).first)

        func assertVisible(_ location: Int, file: StaticString = #filePath, line: UInt = #line) {
            container.applyMarkdownRendering(preservingSelection: true)
            container.forceVisibleTextLayout()
            XCTAssertEqual(view.selectedRange(), NSRange(location: location, length: 0), file: file, line: line)
            XCTAssertIdentical(editor.window.firstResponder, view, file: file, line: line)
            let screenRect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            let caret = view.convert(editor.window.convertFromScreen(screenRect), from: nil)
            XCTAssertTrue(
                view.visibleRect.insetBy(dx: -2, dy: -2).contains(NSPoint(x: caret.midX, y: caret.midY)),
                "The writing position must be visible after the editor lays out the text",
                file: file,
                line: line
            )
        }

        container.handleMoveSectionDown(outlineMoveNotification(
            .moveHiMarkdownSectionDown,
            heading: heading,
            window: editor.window
        ))
        let movedCaret = NSMaxRange((view.string as NSString).range(of: "BODY."))
        assertVisible(movedCaret)

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        assertVisible(originalCaret)
        undo.redo()
        assertVisible(movedCaret)
    }

    func testOutlineSectionMoveCollapsesCrossSectionSelectionAfterTheHeadingPrefix() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let original = "# First\n\nFIRST.\n\n# Second\n\nSECOND."
        container.updateText(original)
        let throughSecondBody = NSMaxRange((original as NSString).range(of: "SEC"))
        let selected = NSRange(location: 0, length: throughSecondBody)
        view.setSelectedRange(selected)
        container.applyMarkdownRendering(preservingSelection: true)
        let heading = try XCTUnwrap(MarkdownOutline.items(for: original).first)

        container.handleMoveSectionDown(outlineMoveNotification(
            .moveHiMarkdownSectionDown,
            heading: heading,
            window: editor.window
        ))

        let moved = view.string
        let startOfTitle = (moved as NSString).range(of: "First").location
        XCTAssertEqual(view.selectedRange(), NSRange(location: startOfTitle, length: 0))
        view.insertText("q", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, moved.replacingOccurrences(of: "# First", with: "# qFirst"))
        XCTAssertEqual(MarkdownOutline.items(for: view.string).map(\.title), ["Second", "qFirst"])
    }

    func testOutlineSectionMoveRestoresTheCaretOnUndoAndRedo() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n"
        container.updateText(doc)
        let initialCaret = NSRange(location: NSMaxRange((doc as NSString).range(of: "aaa")), length: 0)
        container.textView.setSelectedRange(initialCaret)

        let aLocation = MarkdownOutline.items(for: doc).first { $0.title == "A" }!.sourceRange.location
        XCTAssertTrue(container.applyOutlineSectionMove(headingLocation: aLocation, move: .down))
        let reordered = container.textView.string
        let reorderedCaret = container.textView.selectedRange()
        XCTAssertNotEqual(reordered, doc)

        let undo = try XCTUnwrap(container.textView.undoManager)
        undo.undo()
        XCTAssertEqual(container.textView.string, doc)
        XCTAssertEqual(container.textView.selectedRange(), initialCaret)
        undo.redo()
        XCTAssertEqual(container.textView.string, reordered)
        XCTAssertEqual(container.textView.selectedRange(), reorderedCaret)
        undo.undo()
        container.textView.insertText("w", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(container.textView.string, doc.replacingOccurrences(of: "aaa", with: "aaaw"))
    }

    func testOutlineMoveHasItsOwnUndoStepBetweenTypingEdits() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let original = "# A\n\naaa\n\n# B\n\nbbb\n"
        container.updateText(original)
        let caret = NSRange(location: NSMaxRange((original as NSString).range(of: "aaa")), length: 0)
        view.setSelectedRange(caret)
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        let typedBeforeMove = view.string
        let beforeMoveCaret = view.selectedRange()
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))

        let heading = try XCTUnwrap(MarkdownOutline.items(for: typedBeforeMove).first)
        container.handleMoveSectionDown(outlineMoveNotification(
            .moveHiMarkdownSectionDown,
            heading: heading,
            window: editor.window
        ))
        let moved = view.string
        XCTAssertEqual(moved, "# B\n\nbbb\n\n# A\n\naaax\n")
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))

        view.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, moved)
        undo.undo()
        XCTAssertEqual(view.string, typedBeforeMove)
        XCTAssertEqual(view.selectedRange(), beforeMoveCaret)
        undo.undo()
        XCTAssertEqual(view.string, original)
    }

    func testOutlineSectionMoveReturnsFalseWhenNoSibling() {
        let container = MarkdownTextViewContainer()
        let doc = "# A\n\naaa\n\n# B\n\nbbb\n"
        container.updateText(doc)

        let aLocation = MarkdownOutline.items(for: doc).first { $0.title == "A" }!.sourceRange.location
        XCTAssertFalse(container.applyOutlineSectionMove(headingLocation: aLocation, move: .up))
        XCTAssertEqual(container.textView.string, doc)
    }
}

import UIKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownTableCompletionTests: XCTestCase {
    private func editor(source: String, width: CGFloat) -> (MarkdownEditorController, UIWindow) {
        let controller = MarkdownEditorController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 700))
        window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window.frame = CGRect(x: 0, y: 0, width: width, height: 700)
        let host = UIViewController()
        window.rootViewController = host
        controller.textView.frame = window.bounds
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return (controller, window)
    }

    private func tapCell(
        in controller: MarkdownEditorController,
        carrier: Int,
        row: Int,
        column: Int
    ) throws -> TableCellField {
        let context = try XCTUnwrap(controller.tableCellContext(
            carrierLocation: carrier,
            displayRow: row,
            displayColumn: column
        ))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: context.cellRect.midX, y: context.cellRect.midY)))
        return try XCTUnwrap(controller.activeCellField)
    }

    func testDoneAfterAppendKeepsTheNewRowAndUsesTheFollowingParagraph() throws {
        let source = "| Item | Status |\n| --- | --- |\n| One | Ready |"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let field = try tapCell(in: controller, carrier: 0, row: 1, column: 1)
        field.text = "Saved"
        let suffix = "\n| Two | Open |\n\nAfter."
        try controller.appendDocumentSuffix(suffix)
        XCTAssertIdentical(controller.activeCellField, field)
        XCTAssertEqual(field.context?.displayRowCount, 3)
        field.onCommit?(field, .done)

        let expected = source.replacingOccurrences(of: "Ready", with: "Saved") + suffix
        XCTAssertEqual(controller.source, expected)
        XCTAssertEqual(controller.textView.selectedRange.location, (expected as NSString).range(of: "After.").location)
    }

    /// The caret leaves the table for prose, so the keyboard gets other settings a moment
    /// later. That once emptied the history of the document.
    func testUndoReturnsToTheCellAfterTheKeyboardHasOtherSettings() async throws {
        let source = "| Item | Status |\n| --- | --- |\n| Alpha | Ready |"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let field = try tapCell(in: controller, carrier: 0, row: 1, column: 0)
        XCTAssertTrue(field.isFirstResponder)
        field.text = "AlphaX"
        field.onCommit?(field, .returnKey)
        XCTAssertTrue(controller.textView.isFirstResponder)
        XCTAssertNotEqual(controller.source, source)
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertNotEqual(controller.textView.typingHelp, .none, "the settings for prose are in use")
        // UIKit ends editing when the simulator's keyboard service goes away, and without the
        // keyboard Undo leaves the cell closed.
        if !controller.textView.isFirstResponder { XCTAssertTrue(controller.textView.becomeFirstResponder()) }

        let undo = try XCTUnwrap(controller.textView.undoManager)
        XCTAssertTrue(undo.canUndo)
        XCTAssertTrue(controller.editingControls.state.canUndo, "the button knows about it")
        undo.undo()
        XCTAssertEqual(controller.source, source)
        XCTAssertEqual(controller.activeCellField?.text, "Alpha")
        XCTAssertFalse(controller.editingControls.state.canUndo)
        XCTAssertTrue(controller.editingControls.state.canRedo)
    }

    func testTapAppendedRowCommitsThePreviousDraft() throws {
        let source = "| Item | Status |\n| --- | --- |\n| One | Ready |"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let first = try tapCell(in: controller, carrier: 0, row: 1, column: 1)
        first.text = "Updated"
        let suffix = "\n| Two | Open |"
        try controller.appendDocumentSuffix(suffix)
        let next = try tapCell(in: controller, carrier: 0, row: 2, column: 1)
        XCTAssertEqual(next.text, "Open")
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "Ready", with: "Updated") + suffix)
    }

    func testDoneSavesTheDraftAndCreatesTheSmallestParagraphBreak() throws {
        for (suffix, added) in [("", "\r\n\r\n"), ("\r\n", "\r\n"), ("\r\n\r\n", ""), ("\r\n  ", "\r\n")] {
            let source = "Before\r\n\r\n| Item | Status |\r\n| --- | --- |\r\n| One | Ready |" + suffix
            let (controller, window) = editor(source: source, width: 390)
            defer { window.isHidden = true }
            let view = controller.textView
            let carrier = (source as NSString).range(of: "| Item").location
            let field = try tapCell(in: controller, carrier: carrier, row: 1, column: 1)
            var publications: [String] = []
            controller.onSourceChange = { publications.append($0) }
            field.selectedRange = NSRange(location: 0, length: 5)
            field.insertText("茶🍵")

            field.onCommit?(field, .done)

            let saved = source.replacingOccurrences(of: "Ready", with: "茶🍵") + added
            XCTAssertEqual(Array(controller.source.utf8), Array(saved.utf8))
            XCTAssertEqual(publications, [saved])
            XCTAssertNil(controller.activeCellField)
            XCTAssertFalse(view.isFirstResponder)
            XCTAssertEqual(view.selectedRange, NSRange(location: saved.utf16.count, length: 0))
            let undo = try XCTUnwrap(view.undoManager)
            undo.undo()
            XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
            XCTAssertEqual(view.selectedRange, NSRange(location: "Before".utf16.count, length: 0))
            undo.redo()
            XCTAssertEqual(Array(controller.source.utf8), Array(saved.utf8))
            XCTAssertEqual(view.selectedRange.location, saved.utf16.count)
            XCTAssertTrue(view.becomeFirstResponder())
            view.insertText("Next | prose")
            XCTAssertEqual(controller.source, saved + "Next | prose")
        }
    }

    func testHardwareReturnTransfersFocusAndUndoCanReopenAQuotedCell() throws {
        let source = "> > | Key | Note |\r\n>>| --- | ---: |\n >> | 茶 | brew<br />now |"
        let (controller, window) = editor(source: source, width: 820)
        defer { window.isHidden = true }
        let view = controller.textView
        let field = try tapCell(in: controller, carrier: 4, row: 1, column: 1)
        XCTAssertTrue(field.isFirstResponder)
        field.selectedRange = NSRange(location: 0, length: 4)
        field.insertText("茶|new")

        XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
        let saved = source.replacingOccurrences(of: "brew<br />now", with: "茶\\|new<br />now") + "\n\n"
        XCTAssertEqual(Array(controller.source.utf8), Array(saved.utf8))
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertEqual(view.selectedRange.location, saved.utf16.count)

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
        let restored = try XCTUnwrap(controller.activeCellField)
        XCTAssertTrue(restored.isFirstResponder)
        XCTAssertEqual(restored.text, "brew\nnow")
        XCTAssertTrue(restored.handleCellKey(.keyboardZ, modifiers: [.command, .shift]))
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertEqual(Array(controller.source.utf8), Array(saved.utf8))
        XCTAssertEqual(view.selectedRange.location, saved.utf16.count)
    }

    func testUndoAfterDoneKeepsAnIsolatedTableSafeWithTheKeyboardHidden() throws {
        let source = "| Item | Status |\n| --- | --- |\n| One | Ready |"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let view = controller.textView
        let field = try tapCell(in: controller, carrier: 0, row: 1, column: 1)
        field.text = "Saved"
        field.onCommit?(field, .done)
        let undo = try XCTUnwrap(view.undoManager)

        undo.undo()

        XCTAssertFalse(view.isFirstResponder)
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(view.selectedRange, NSRange(location: source.utf16.count, length: 0))
        XCTAssertEqual(controller.source, source)

        XCTAssertTrue(view.becomeFirstResponder())
        let resumed = expectation(description: "Restore the editing cell on focus")
        DispatchQueue.main.async { resumed.fulfill() }
        wait(for: [resumed], timeout: 10)
        let restored = try XCTUnwrap(controller.activeCellField)
        XCTAssertTrue(restored.isFirstResponder)
        restored.insertText(" again")
        restored.onCommit?(restored, .done)
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "Ready", with: "Ready again") + "\n\n")
    }

    func testHardwareReturnSkipsAQuotedGridAndGeneratedRuleToResumeAtTheNextHeading() throws {
        let table = "| Item | Status |\r\n| --- | --- |\r\n| One | Ready |"
        let afterTable = "\r\n\r\n> | Key | Value |\n> | --- | --- |\n> | Next | Stable |\n\n---\n\n## After"
        let source = "Before\r\n\r\n" + table + afterTable
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let view = controller.textView
        let carrier = (source as NSString).range(of: "| Item").location
        let field = try tapCell(in: controller, carrier: carrier, row: 1, column: 1)
        field.selectedRange = NSRange(location: 0, length: 5)
        field.insertText("茶🍵")

        XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
        let saved = source.replacingOccurrences(of: "Ready", with: "茶🍵")
        let heading = (saved as NSString).range(of: "After")
        XCTAssertEqual(Array(controller.source.utf8), Array(saved.utf8))
        XCTAssertNil(controller.activeCellField)
        XCTAssertTrue(view.isFirstResponder)
        XCTAssertEqual(view.selectedRange, NSRange(location: heading.location, length: 0))

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
        XCTAssertEqual(
            view.selectedRange,
            NSRange(location: (source as NSString).range(of: "After").location, length: 0)
        )
        undo.redo()
        XCTAssertEqual(view.selectedRange, NSRange(location: heading.location, length: 0))
        view.insertText("Revised ")
        XCTAssertEqual(controller.source, saved.replacingOccurrences(of: "## After", with: "## Revised After"))
    }

    func testDoneSelectsTheBodyOfTheFollowingCodeBlockAndDismissesTheKeyboard() throws {
        let source = "| Item | Status |\n| --- | --- |\n| One | Ready |\n\n```swift\nlet value = 1\n```"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let view = controller.textView
        let field = try tapCell(in: controller, carrier: 0, row: 1, column: 1)

        field.onCommit?(field, .done)

        XCTAssertNil(controller.activeCellField)
        XCTAssertFalse(view.isFirstResponder)
        XCTAssertEqual(controller.source, source)
        XCTAssertEqual(
            view.selectedRange,
            NSRange(location: (source as NSString).range(of: "let value").location, length: 0)
        )
        XCTAssertEqual(view.undoManager?.canUndo, false)
    }

    func testReturnKeepsNestedQuoteHeadingListAndFenceMarkersIntact() throws {
        let table = "| Item | Status |\n| --- | --- |\n| One | Ready |"
        for (prefix, suffix) in [
            ("> > ", ""), ("> ## ", " ##"), ("> - [ ] ", ""),
            (">   10. ", ""), ("> ```swift\n> ", "\n> ```"), ("> > [!NOTE]\n> > ", ""),
        ] {
            let source = table + "\n\n" + prefix + "After" + suffix
            let (controller, window) = editor(source: source, width: 390)
            defer { window.isHidden = true }
            let view = controller.textView
            let field = try tapCell(in: controller, carrier: 0, row: 1, column: 1)

            XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
            XCTAssertTrue(view.isFirstResponder)
            XCTAssertEqual(
                view.selectedRange,
                NSRange(location: (source as NSString).range(of: "After").location, length: 0)
            )
            view.insertText("New ")
            XCTAssertEqual(controller.source, source.replacingOccurrences(of: "After", with: "New After"))
        }
    }

    func testReturnCreatesAParagraphBeforeARuleWithNoFollowingProse() throws {
        let table = "| Item | Status |\r\n| --- | --- |\r\n| One | Ready |"
        for (breakCount, priorText) in [(1, ""), (2, ""), (3, "Before\r\n\r\n"), (4, "")] {
            let separator = String(repeating: "\r\n", count: breakCount)
            let source = priorText + table + separator + "***"
            let (controller, window) = editor(source: source, width: 390)
            defer { window.isHidden = true }
            let view = controller.textView
            let field = try tapCell(in: controller, carrier: priorText.utf16.count, row: 1, column: 1)
            field.selectedRange = NSRange(location: 0, length: 5)
            field.insertText("茶")

            XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
            XCTAssertTrue(view.isFirstResponder)
            let savedTable = priorText + table.replacingOccurrences(of: "Ready", with: "茶")
            let saved = savedTable + "\r\n\r\n\r\n\r\n***"
            XCTAssertEqual(Array(controller.source.utf8), Array(saved.utf8))
            let undo = try XCTUnwrap(view.undoManager)
            undo.undo()
            XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
            if let restored = controller.activeCellField {
                XCTAssertTrue(restored.handleCellKey(.keyboardZ, modifiers: [.command, .shift]))
            } else {
                undo.redo()
            }
            view.insertText("Between")
            XCTAssertEqual(controller.source, savedTable + "\r\n\r\nBetween\r\n\r\n***")
        }
    }

    func testReturnSkipsAQuotedTableRevealedByTheBackgroundCaret() throws {
        let table = "| Item | Status |\n| --- | --- |\n| One | Ready |"
        let source = table + "\n\n> | Key | Value |\n> | --- | --- |\n> | Next | Stable |\n\nAfter"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let view = controller.textView
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: (source as NSString).range(of: "Stable").location, length: 0)
        controller.applyRendering(preservingSelection: true)
        let quoteCarrier = (source as NSString).range(of: "| Key").location
        XCTAssertNil(controller.tableCellContext(carrierLocation: quoteCarrier, displayRow: 1, displayColumn: 1))
        let field = try tapCell(in: controller, carrier: 0, row: 1, column: 1)

        XCTAssertTrue(field.handleCellKey(.keyboardReturnOrEnter, modifiers: []))
        XCTAssertEqual(
            view.selectedRange,
            NSRange(location: (source as NSString).range(of: "After").location, length: 0)
        )
        view.insertText("New ")
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "After", with: "New After"))
    }

    func testClosingTheDocumentCommitsWithoutAddingABlankLine() throws {
        let source = "| Item | Status |\n| --- | --- |\n| One | Ready |"
        let (controller, window) = editor(source: source, width: 390)
        defer { window.isHidden = true }
        let field = try tapCell(in: controller, carrier: 0, row: 1, column: 1)
        field.text = "Saved"
        controller.commitPendingInput()
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "Ready", with: "Saved"))
        XCTAssertNil(controller.activeCellField)
    }
}

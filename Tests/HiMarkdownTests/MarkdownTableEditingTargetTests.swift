import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableEditingTargetTests: XCTestCase {
    func testSourceModeCommitsAndKeepsTheCaretInTheEditedCell() async throws {
        let intro = "# Introduction\n\n" + String(repeating: "Earlier notes.\n\n", count: 42)
        let table = "| Name | Status |\n| --- | --- |\n| West pool | Pending |"
        let original = intro + table + "\n\nAfter the table."
        var source = original
        let host = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 720, height: 240))
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        let session = UUID()
        container.installDocumentSession(session)
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.layoutSubtreeIfNeeded()
        container.updateText(source)
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()

        let cell = try XCTUnwrap(view.makeTableCellContext(
            carrierLocation: intro.utf16.count,
            displayRow: 1,
            displayColumn: 1
        ))
        view.scrollToVisible(cell.cellFrame.insetBy(dx: 0, dy: -28))
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: intro.utf16.count, displayRow: 1, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.selectAll(nil)
        input.insertText("Ready", replacementRange: input.selectedRange())

        // SwiftUI supplies the pre-switch binding snapshot while configuration
        // commits the cell. The native edit must survive this representable update.
        var behavior = EditorBehaviorOptions.default
        behavior.sourceCodeMode = true
        let editor = MarkdownEditorView(
            text: Binding(get: { original }, set: { source = $0 }),
            documentSessionID: session,
            openDocumentSessionIDs: [session],
            behaviorOptions: behavior
        )
        editor.updateEditor(container, coordinator: coordinator)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }

        XCTAssertNil(view.activeTableCellField)
        XCTAssertTrue(host.window.firstResponder === view)
        let content = (view.string as NSString).range(of: "Ready")
        XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(content), length: 0))
        let glyph = try XCTUnwrap(view.glyphRect(forCharacterRange: content))
        XCTAssertTrue(view.visibleRect.intersects(glyph))

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        let pending = (view.string as NSString).range(of: "Pending")
        XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(pending), length: 0))
        undo.redo()
        XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(content), length: 0))
        view.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(
            source,
            intro + table.replacingOccurrences(of: "Pending", with: "Ready!") + "\n\nAfter the table."
        )
    }

    func testBindingUpdateBetweenAppendingARowAndPublishingCannotRollBackTheEdit() async throws {
        let original = "| A | B |\n| :- | -: |\n\n"
        var model = original
        let session = UUID()
        let editor = MarkdownEditorView(
            text: Binding(get: { model }, set: { model = $0 }),
            documentSessionID: session,
            openDocumentSessionIDs: [session]
        )
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = editor.makeCoordinator()
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        editor.updateEditor(container, coordinator: coordinator)
        container.applyMarkdownRendering(preservingSelection: true)
        container.ensureFullDocumentLayout()

        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 0, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        input.selectAll(nil)
        input.insertText("你好", replacementRange: input.selectedRange())
        // Focus changes can update the representable before the outer command
        // has delivered its final text to the binding.
        let expected = "| A | 你好 |\n| :- | -: |\n|    |    |\n\n"
        container.withStructuredEdit {
            input.doCommand(by: #selector(NSResponder.insertTab(_:)))
            XCTAssertEqual(model, original)
            XCTAssertEqual(view.string, expected)
            editor.updateEditor(container, coordinator: coordinator)
            XCTAssertEqual(view.string, expected)
        }
        XCTAssertEqual(model, expected)
        let next = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        XCTAssertEqual(next.owningCell?.editContext?.displayRow, 1)
        XCTAssertEqual(next.owningCell?.editContext?.column, 0)
        next.undoDraft(nil)
        XCTAssertEqual(model, original)
        XCTAssertEqual(view.string, original)
        let restored = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
        restored.redoDraft(nil)
        XCTAssertEqual(model, expected)
        XCTAssertEqual(view.string, expected)
    }

    func testDifferentSourceDuringACommandIsStillAnExternalReplacement() {
        for modelChangedFirst in [false, true] {
            var model = "Old"
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { model }, set: { model = $0 }))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            container.updateText(model)
            if modelChangedFirst { model = "Changed externally" }
            container.withStructuredEdit {
                view.insertText("!", replacementRange: NSRange(location: 3, length: 0))
                if !modelChangedFirst { model = "Changed externally" }
                container.updateTextDeferringRender(model)
            }
            XCTAssertEqual(view.string, "Changed externally")
            XCTAssertEqual(model, "Changed externally")
        }
    }

    func testUndoAfterTabAndEscapeRestoresTheEditedCellForTyping() async throws {
        let intro = "Paragraph before the grid.\n\n"
        let table = "| Station | Observation | Count |\n| --- | --- | --- |\n| North pool | Checked | 8 |\n| Outer ledge | Pending | 17 |"
        var source = intro + table + "\n\nAfter the table."
        let original = source
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        view.setSelectedRange(NSRange(location: intro.utf16.count - 2, length: 0))
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: intro.utf16.count, displayRow: 2, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("!", replacementRange: NSRange(location: 7, length: 0))
        input.doCommand(by: #selector(NSResponder.insertTab(_:)))
        let next = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(next.editContext?.column, 2)
        let count = try XCTUnwrap(next.currentEditor() as? NSTextView)
        count.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertNil(view.activeTableCellField)

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()

        XCTAssertEqual(source, original)
        let restored = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(restored.editContext?.displayRow, 2)
        XCTAssertEqual(restored.editContext?.column, 1)
        let restoredEditor = try XCTUnwrap(restored.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === restoredEditor)
        restored.performDocumentHistory(redo: true)
        XCTAssertEqual(source, original.replacingOccurrences(of: "Pending", with: "Pending!"))
        let redone = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(redone.editContext?.displayRow, 2)
        XCTAssertEqual(redone.editContext?.column, 1)
        let redoneEditor = try XCTUnwrap(redone.currentEditor() as? NSTextView)
        XCTAssertTrue(host.window.firstResponder === redoneEditor)
        redoneEditor.insertText("?", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.dismissTableCellEditor(commit: true)
        XCTAssertEqual(source, original.replacingOccurrences(of: "Pending", with: "Pending!?"))
    }

    func testSourceHandoffMapsSelectionAcrossEscapesInAQuotedTable() async throws {
        let intro = "Paragraph before the grid.\n\n"
        let table = "> | Place | Status |\n> | --- | --- |\n> | West pool | Green \\| 👩‍💻<br />Pending |"
        var source = intro + table + "\n\nAfter the table."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let carrier = (source as NSString).range(of: "| Place").location
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 1, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(input.string, "Green | 👩‍💻\nPending")
        input.replaceCharacters(in: NSRange(location: 0, length: 5), with: "  Blue")
        input.didChangeText()
        input.setSelectedRange((input.string as NSString).range(of: "Pending"))

        container.sourceCodeMode = true

        let expected = intro + table.replacingOccurrences(of: "Green", with: "Blue") + "\n\nAfter the table."
        XCTAssertEqual(source, expected)
        let target = (source as NSString).range(of: "Pending")
        XCTAssertEqual(view.selectedRange(), target)
        XCTAssertTrue(host.window.firstResponder === view)
        view.insertText("Done", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(source, expected.replacingOccurrences(of: "Pending", with: "Done"))
    }

    func testSourceHandoffKeepsTheCaretInAnUnchangedCell() async throws {
        let intro = "Above the grid.\n\n"
        let source = intro + "| Place | Status |\n| --- | --- |\n| West pool | Pending |\n\nAfter the table."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: intro.utf16.count, displayRow: 1, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertNotNil(view.activeTableCellField?.currentEditor())

        container.sourceCodeMode = true

        let target = (source as NSString).range(of: "Pending")
        XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(target), length: 0))
        XCTAssertEqual(view.string, source)
        XCTAssertTrue(host.window.firstResponder === view)
    }

    func testSourceHandoffMaterializesTheSelectedMissingColumn() async throws {
        let intro = "Above the grid.\n\n"
        let table = "| Place | Status | Notes |\n| --- | --- | --- |\n| West pool |"
        var source = intro + table
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: intro.utf16.count, displayRow: 1, displayColumn: 2))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }

        container.sourceCodeMode = true
        XCTAssertEqual(source, intro + table + "  |  |")
        view.insertText("Verify", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(source, intro + table + "  | Verify |")
    }

    func testSourceOffsetsDistinguishLiteralTagsFromDraftNewlines() {
        let draft = "a<br>bc `one\\\nnext`"
        let cell = MarkdownTableModel.sourceCell(forEditingText: draft)
        let raw = cell as NSString
        let draftText = draft as NSString
        for word in ["bc", "next"] {
            let inDraft = draftText.range(of: word)
            let inSource = raw.range(of: word)
            XCTAssertEqual(
                MarkdownTableModel.sourceOffset(forEditingOffset: inDraft.location, in: cell, draft: draft),
                inSource.location
            )
            XCTAssertEqual(
                MarkdownTableModel.sourceOffset(forEditingOffset: NSMaxRange(inDraft), in: cell, draft: draft),
                NSMaxRange(inSource)
            )
        }
    }
}

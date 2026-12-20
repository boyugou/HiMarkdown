import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableCellCloseTests: XCTestCase {
    private let source = """
    # Close cell QA

    | Item | Status |
    | --- | --- |
    | Map | Pending |

    After-table sentinel.
    """

    func testCancelLeavesTheNextKeystrokeInTheSameCell() throws {
        let (host, input) = try openCell()
        let document = cleanDocument()
        input.insertText("Checking", replacementRange: NSRange(location: 0, length: 7))
        input.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertTrue(host.window.hasFocusedTableCellDraft)

        let close = DocumentCloseDecisionController(
            pendingEditDocumentID: host.window.hasFocusedTableCellDraft ? document.sessionID : nil,
            promptForUnsavedChanges: { target in
                XCTAssertEqual(target.sessionID, document.sessionID)
                XCTAssertEqual(host.container.textView.string, self.source)
                return .cancel
            },
            saveDocument: { _ in XCTFail("Cancel must not save the cell."); return false },
            discardDocument: { _ in XCTFail("Cancel must not discard the cell."); return false }
        )

        XCTAssertFalse(close.shouldClose(document))
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.selectedRange(), NSRange(location: 2, length: 0))
        let responder = try XCTUnwrap(host.window.firstResponder as? NSTextView)
        responder.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(input.string, "Chxecking")
        XCTAssertEqual(host.container.textView.string, source)
        XCTAssertTrue(input.undoManager?.canUndo == true)
    }

    func testCancelingWindowCloseKeepsMarkedTextWhileAnotherTabGetsASaveDecision() throws {
        let (host, input) = try openCell()
        let document = cleanDocument()
        var other = cleanDocument()
        other.text += "\nBackground edit."
        let background = other
        input.setMarkedText(
            "测试",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: 0, length: 7)
        )
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertTrue(host.window.hasFocusedTableCellDraft)

        let close = DocumentCloseDecisionController(
            pendingEditDocumentID: host.window.hasFocusedTableCellDraft ? document.sessionID : nil,
            promptForUnsavedChanges: { $0.sessionID == background.sessionID ? .save : .cancel },
            saveDocument: { target in
                XCTAssertEqual(target.sessionID, background.sessionID)
                return true
            }
        )
        let delegate = WindowCloseGuardDelegate(willClose: host.window.discardFocusedTableCellDraft) {
            close.closePlan(for: [background, document])
        }

        XCTAssertFalse(delegate.windowShouldClose(host.window))
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertTrue(input.hasMarkedText())
        XCTAssertEqual(input.string, "测试")
        XCTAssertEqual(host.container.textView.string, source)
    }

    func testSavingOnCloseWritesTheLiveCellToTheSelectedFile() throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Close cell QA.md")
        try source.write(to: url, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        let document = try service.load(url)
        let (host, input) = try openCell()
        input.insertText("Ready", replacementRange: NSRange(location: 0, length: 7))

        let close = DocumentCloseDecisionController(
            pendingEditDocumentID: host.window.hasFocusedTableCellDraft ? document.sessionID : nil,
            promptForUnsavedChanges: { _ in .save },
            saveDocument: { target in
                NotificationCenter.default.post(
                    name: .commitHiMarkdownPendingEditorEdits,
                    object: host.window,
                    userInfo: [TableCellSaveOption.continueEditing: true]
                )
                var edited = target
                edited.text = host.container.textView.string
                return DocumentSaveController(saveDocument: service.save).save(&edited, to: url).didSave
            }
        )

        XCTAssertTrue(close.shouldClose(document))
        XCTAssertEqual(try service.load(url).text, source.replacingOccurrences(of: "Pending", with: "Ready"))
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertFalse(host.window.hasFocusedTableCellDraft)
    }

    func testAConfirmedNativeWindowCloseDisarmsTheLiveDraft() throws {
        let (host, input) = try openCell()
        let document = cleanDocument()
        input.insertText("Discard this", replacementRange: NSRange(location: 0, length: 7))
        let close = DocumentCloseDecisionController(
            pendingEditDocumentID: document.sessionID,
            promptForUnsavedChanges: { _ in .discard },
            saveDocument: { _ in XCTFail("Discard must not save the cell."); return false }
        )
        let delegate = WindowCloseGuardDelegate(willClose: host.window.discardFocusedTableCellDraft) {
            close.closePlan(for: [document])
        }
        host.window.delegate = delegate
        host.window.isReleasedWhenClosed = false

        XCTAssertTrue(delegate.windowShouldClose(host.window))
        XCTAssertTrue(host.window.firstResponder === input, "Approval alone may be followed by a canceled Quit.")
        host.window.close()

        XCTAssertNil(host.container.textView.activeTableCellField)
        XCTAssertEqual(host.container.textView.string, source)
    }

    private func cleanDocument() -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Close cell QA.md",
            text: source,
            fileURL: nil,
            savedText: source,
            loadedFileModificationDate: nil
        )
    }

    private func openCell() throws -> (MarkdownTextViewFocusedEditor, NSTextView) {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.updateText(source)
        host.container.applyMarkdownRendering(preservingSelection: true)
        let manager = try XCTUnwrap(view.layoutManager)
        manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let carrier = (source as NSString).range(of: "| Item").location
        let context = try XCTUnwrap(view.makeTableCellContext(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1
        ))
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: view, context: context)
        view.addSubview(field)
        XCTAssertTrue(host.window.makeFirstResponder(field))
        return (host, try XCTUnwrap(field.currentEditor() as? NSTextView))
    }
}

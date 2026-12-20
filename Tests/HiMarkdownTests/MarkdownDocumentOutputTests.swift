import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownDocumentOutputTests: XCTestCase {
    func testExportAndPrintFollowTheOpenDocumentWhenAControlHasFocus() {
        for command in AppCommandDefinition.exportCommands + AppCommandDefinition.documentPrintCommands {
            XCTAssertTrue(
                command.isEnabled(workspaceFolderAvailable: false, documentOpen: true),
                "\(command.id) must work with an open document and no editing focus"
            )
            XCTAssertTrue(
                command.isEnabled(workspaceFolderAvailable: false, tableCellEditorAvailable: true, documentOpen: true),
                "\(command.id) must work while editing a cell in the open document"
            )
            XCTAssertFalse(
                command.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true),
                "\(command.id) needs an open document"
            )
        }
    }

    func testSnapshotIncludesTheLiveQuotedCellWithoutChangingTheDocumentOrFocus() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let original = "# Report\r\n\r\n> | Item | Note |\r\n> | --- | --- |\r\n> | Tea | Ready |\r\n\r\nEnd"
        host.window.layoutIfNeeded()
        container.updateText(original)
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Report.md")
        container.documentURL = url
        container.workspaceImageAccess = WorkspaceImageAccess(folderURL: folder, revision: 1)
        let carrier = (original as NSString).range(of: "| Item").location
        XCTAssertTrue(view.openTableCellEditor(
            carrierLocation: carrier,
            displayRow: 1,
            displayColumn: 1,
            selectAll: true
        ))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setMarkedText(
            "茶|ready",
            selectedRange: NSRange(location: 7, length: 0),
            replacementRange: input.selectedRange()
        )
        XCTAssertTrue(input.hasMarkedText())
        let selection = input.selectedRange()
        let snapshot = container.documentOutputSnapshot()
        XCTAssertEqual(snapshot.source, original.replacingOccurrences(of: "Ready", with: "茶\\|ready"))
        XCTAssertEqual(snapshot.documentURL, url)
        XCTAssertEqual(snapshot.imageBaseURL, folder)
        XCTAssertEqual(snapshot.workspaceFolderURL, folder)
        XCTAssertEqual(view.string, original)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertEqual(input.string, "茶|ready")
        XCTAssertFalse(input.hasMarkedText())

        view.dismissTableCellEditor(commit: false)
        container.documentURL = folder.appendingPathComponent("Other.md")
        container.workspaceImageAccess = nil
        container.updateText("Another note")
        let nextSnapshot = container.documentOutputSnapshot()
        XCTAssertEqual(nextSnapshot.source, "Another note")
        XCTAssertNil(nextSnapshot.workspaceFolderURL)
        XCTAssertEqual(snapshot.workspaceFolderURL, folder)
        XCTAssertEqual(snapshot.documentURL, url)
        XCTAssertTrue(snapshot.source.contains("# Report"))
    }

    func testSnapshotAcceptsAFormattedInputCandidateBeforeCapturingSource() {
        let original = "**ab** and [cd](note.md)"
        var source = original
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.updateText(original)
        view.setSelectedRange((original as NSString).range(of: "b** and [c"))
        view.setMarkedText(
            "你",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertEqual(source, original)
        XCTAssertTrue(view.hasMarkedText())

        let snapshot = host.container.documentOutputSnapshot()

        XCTAssertEqual(snapshot.source, "**a**你[d](note.md)")
        XCTAssertEqual(source, snapshot.source)
        XCTAssertFalse(view.hasMarkedText())
    }

    func testOutputFailureIsDeliveredOnlyToItsOriginatingWindow() {
        let initiating = makeMarkdownTextViewFocusedEditor()
        let other = makeMarkdownTextViewFocusedEditor()
        let failure = HiMarkdownExportErrorNotification(
            title: "Test output error",
            message: "Could not write the test file."
        )
        var notifications: [HiMarkdownExportErrorNotification] = []
        let observer = NotificationCenter.default.publisher(for: .showHiMarkdownExportError).sink { note in
            XCTAssertNil(HiMarkdownExportErrorNotification.delivered(note, to: other.window))
            XCTAssertNil(HiMarkdownExportErrorNotification.delivered(note, to: nil))
            if let error = HiMarkdownExportErrorNotification.delivered(note, to: initiating.window) {
                notifications.append(error)
            }
        }
        withExtendedLifetime(observer) {
            failure.post(in: initiating.window)
            failure.post(in: nil)
        }
        XCTAssertEqual(notifications, [failure])
    }
}

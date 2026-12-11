import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownDocumentOutputTests: XCTestCase {
    func testExportAndPrintFollowTheOpenDocumentWhenAControlHasFocus() throws {
        let print = try XCTUnwrap(AppCommandDefinition.documentCommands.first { $0.id == "print" })
        for command in AppCommandDefinition.exportCommands + [print] {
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
        let carrier = (original as NSString).range(of: "| Item").location
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 1, displayColumn: 1, selectAll: true))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("茶|ready", replacementRange: input.selectedRange())
        let selection = input.selectedRange()
        let snapshot = container.documentOutputSnapshot()
        XCTAssertEqual(snapshot.source, original.replacingOccurrences(of: "Ready", with: "茶\\|ready"))
        XCTAssertEqual(snapshot.documentURL, url)
        XCTAssertEqual(snapshot.imageBaseURL, folder)
        XCTAssertEqual(view.string, original)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.selectedRange(), selection)
        XCTAssertEqual(input.string, "茶|ready")

        view.dismissTableCellEditor(commit: false)
        container.documentURL = folder.appendingPathComponent("Other.md")
        container.updateText("Another note")
        XCTAssertEqual(container.documentOutputSnapshot().source, "Another note")
        XCTAssertEqual(snapshot.documentURL, url)
        XCTAssertTrue(snapshot.source.contains("# Report"))
    }
}

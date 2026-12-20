import UIKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownQuotedTableEditingTests: XCTestCase {
    private func makeEditor(_ source: String, width: CGFloat = 390) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: width, height: 700)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return controller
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

    func testNestedQuoteCellCommitAndUndoKeepTheAuthoredMarkdown() throws {
        let source = "Before\r\n\r\n> > | Key | Note |\r\n>>| --- | ---: |\n >> | 茶 | brew<br />now |\r\n\r\nAfter"
        let controller = makeEditor(source)
        let window = UIWindow(frame: controller.textView.frame)
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        XCTAssertTrue(controller.textView.becomeFirstResponder())
        let after = (source as NSString).range(of: "After").location
        controller.textView.selectedRange = NSRange(location: after, length: 0)
        controller.applyRendering(preservingSelection: true)
        let carrier = (source as NSString).range(of: "| Key").location
        let field = try tapCell(in: controller, carrier: carrier, row: 1, column: 1)
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertEqual(field.text, "brew\nnow")
        field.selectedRange = NSRange(location: 0, length: 4)
        field.insertText("茶|new")
        field.onCommit?(field, .done)

        let edited = source.replacingOccurrences(of: "brew<br />now", with: "茶\\|new<br />now")
        XCTAssertEqual(Array(controller.source.utf8), Array(edited.utf8))
        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(
            controller.textView.selectedRange,
            NSRange(location: (edited as NSString).range(of: "After").location, length: 0)
        )
        XCTAssertNotNil(controller.tableCellContext(carrierLocation: carrier, displayRow: 1, displayColumn: 1))
        let undo = try XCTUnwrap(controller.textView.undoManager)
        undo.undo()
        XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
        undo.redo()
        XCTAssertEqual(Array(controller.source.utf8), Array(edited.utf8))
    }

    func testTabFromAVirtualCellAddsAQuotedRow() throws {
        let source = ">>|---|---|\r\n> > | one |"
        let controller = makeEditor(source, width: 820)
        controller.textView.selectedRange = NSRange(location: source.utf16.count, length: 0)
        controller.applyRendering(preservingSelection: true)
        let field = try tapCell(in: controller, carrier: 2, row: 0, column: 1)
        XCTAssertTrue(field.handleCellKey(.keyboardTab, modifiers: []))
        let next = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(next.context?.displayRow, 1)
        XCTAssertEqual(next.context?.displayColumn, 0)
        XCTAssertEqual(controller.source, source + "\r\n> > |    |    |")
        XCTAssertEqual(controller.textView.selectedRange.location, controller.source.utf16.count)
    }

    func testPlusCommitsMarkedTextAndAppendsAQuotedRowTogether() throws {
        let source = ">>|---|---|\r\n> > | one |"
        let controller = makeEditor(source, width: 820)
        let window = UIWindow(frame: controller.textView.frame)
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let field = try tapCell(in: controller, carrier: 2, row: 0, column: 1)
        XCTAssertTrue(field.isFirstResponder)
        field.setMarkedText("中文|茶", selectedRange: NSRange(location: 4, length: 0))
        XCTAssertNotNil(field.markedTextRange)
        var sourceChanges: [String] = []
        controller.onSourceChange = { sourceChanges.append($0) }

        let toolbar = try XCTUnwrap(field.inputAccessoryView?.subviews.first { $0 is UIToolbar } as? UIToolbar)
        let action = try XCTUnwrap(
            toolbar.items?.first { $0.accessibilityIdentifier == "table-cell.next" }?
                .primaryAction
        )
        let button = UIButton(primaryAction: action)
        button.sendActions(for: .primaryActionTriggered)

        let edited = ">>|---|---|\r\n> > | one | 中文\\|茶 |\r\n> > |    |    |"
        XCTAssertEqual(Array(controller.source.utf8), Array(edited.utf8))
        XCTAssertEqual(sourceChanges, [edited])
        let appended = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(appended.context?.displayRow, 1)
        XCTAssertEqual(appended.context?.displayColumn, 0)
        XCTAssertTrue(appended.isFirstResponder)

        XCTAssertTrue(appended.handleCellKey(.keyboardZ, modifiers: .command))
        XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
        XCTAssertEqual(controller.activeCellField?.context?.displayColumn, 1)
        XCTAssertEqual(controller.activeCellField?.text, "")
    }

    func testDeeplyQuotedTrailingCellStaysInsideANarrowViewport() throws {
        let prefix = String(repeating: ">", count: 8) + " "
        let source = ["| Item | Status |", "| --- | --- |", "| One | Ready |"].map { prefix + $0 }
            .joined(separator: "\n")
        let controller = makeEditor(source, width: 260)
        let field = try tapCell(in: controller, carrier: prefix.utf16.count, row: 1, column: 1)
        XCTAssertEqual(field.text, "Ready")
        XCTAssertLessThanOrEqual(
            field.frame.maxX,
            controller.textView.bounds.maxX - controller.textView.textContainerInset.right
        )
    }

    func testResizeThatRemovesTheGridCommitsTheDraftIntoItsOriginalCell() throws {
        let prefix = String(repeating: ">", count: 18) + " "
        let source = ["| Item | Status |", "| --- | --- |", "| One | Ready |"].map { prefix + $0 }
            .joined(separator: "\n")
        let controller = makeEditor(source, width: 820)
        let field = try tapCell(in: controller, carrier: prefix.utf16.count, row: 1, column: 1)
        field.text = "Reviewed"
        controller.textView.frame.size.width = 250
        controller.textView.layoutIfNeeded()
        controller.reflowActiveCellEditorAfterResize(contentWidthChanged: true)

        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "Ready", with: "Reviewed"))
        XCTAssertNil(controller.tableCellContext(carrierLocation: prefix.utf16.count, displayRow: 1, displayColumn: 1))
    }

    func testTextDropAfterTheGridCommitsDraftAndRebasesTheInsertion() throws {
        let source = "> | Item | Status |\n> | --- | --- |\n> | One | Ready |\n\nAfter"
        let controller = makeEditor(source)
        let field = try tapCell(in: controller, carrier: 2, row: 1, column: 1)
        field.text = "Reviewed"
        let location = (source as NSString).range(of: "After")
        controller.pasteSanitizedAtDropLocation("Text before ", at: location)

        XCTAssertEqual(
            controller.source,
            source.replacingOccurrences(of: "Ready", with: "Reviewed")
                .replacingOccurrences(of: "After", with: "Text before After")
        )
        XCTAssertNil(controller.activeCellField)
    }

    func testPendingCellNeverWritesToTheSourceOfAnotherTable() throws {
        let source = "> | Item | Status |\n> | --- | --- |\n> | One | Ready |"
        let controller = makeEditor(source)
        let field = try tapCell(in: controller, carrier: 2, row: 1, column: 1)
        field.text = "Reviewed"
        let inserted = "> | First | Table |\n> | --- | --- |\n> | New | Draft |\n\n"
        controller.textView.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: inserted)
        field.onCommit?(field, .done)

        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, inserted + source)
    }

    func testContentsTapCommitsTheDraftAndFollowsTheUpdatedHeading() throws {
        let source = "[toc]\n\n> | Item | Status |\n> | --- | --- |\n> | One | Ready |\n\n## Details"
        let controller = makeEditor(source)
        let carrier = (source as NSString).range(of: "| Item").location
        let field = try tapCell(in: controller, carrier: carrier, row: 1, column: 1)
        field.text = "Reviewed"
        let row = try XCTUnwrap(controller.textView.tableOfContentsRowDrawItems().first)
        XCTAssertTrue(controller.scrollToTableOfContentsHeading(at: CGPoint(x: row.rect.midX, y: row.rect.midY)))

        XCTAssertNil(controller.activeCellField)
        XCTAssertEqual(controller.source, source.replacingOccurrences(of: "Ready", with: "Reviewed"))
        XCTAssertEqual(controller.outlineLocation, (controller.source as NSString).range(of: "## Details").location)
    }
}

import EditorKit
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Making and reshaping a table from the controls of its cells.
@MainActor
final class MarkdownTableCommandTests: XCTestCase {
    private let table = """
    | Tree | Height |
    | ---- | ------ |
    | Oak  | 20     |
    | Pine | 35     |
    """

    /// The document in a window, because a cell takes over the keyboard focus.
    private func editor(_ source: String) -> MarkdownEditorController {
        let controller = EditingControlSupport.editor(source)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        controller.textView.becomeFirstResponder()
        addTeardownBlock { @MainActor in
            controller.cancelActiveCellEditor()
            window.isHidden = true
        }
        return controller
    }

    private func open(_ row: Int, _ column: Int, in controller: MarkdownEditorController, at carrier: Int = 0) throws {
        controller.reopenCellEditor(carrierLocation: carrier, displayRow: row, displayColumn: column)
        try XCTAssertEqual(position(in: controller), [row, column])
    }

    private func position(in controller: MarkdownEditorController) throws -> [Int] {
        let context = try XCTUnwrap(controller.activeCellField?.context, "No cell is open")
        return [context.displayRow, context.displayColumn]
    }

    func testANewTableStartsInItsFirstHeaderCell() throws {
        let controller = editor("Intro")
        controller.perform(EditingAction.table)
        XCTAssertEqual(controller.source, """
        Intro

        |     |     |     |
        | --- | --- | --- |
        |     |     |     |
        """)
        XCTAssertEqual(try position(in: controller), [0, 0])
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertTrue(field.isFirstResponder)
        field.insertText("Tree")
        try EditingControlSupport.press("table-cell.next", for: field)
        XCTAssertEqual(try position(in: controller), [0, 1])
        XCTAssertTrue(controller.source.contains("| Tree |"), controller.source)

        controller.commitPendingInput()
        controller.textView.undoManager?.undo()
        controller.commitPendingInput()
        controller.textView.undoManager?.undo()
        XCTAssertEqual(controller.source, "Intro")
    }

    func testEachCommandChangesTheTableAndGoesOnInTheSensibleCell() throws {
        // From "20", in the first row below the header.
        let expected: [(MarkdownTableCommand, String, [Int])] = [
            (
                .insertRowAbove,
                "| Tree | Height |\n| ---- | ------ |\n|      |        |\n| Oak  | 20     |\n| Pine | 35     |",
                [1, 0]
            ),
            (
                .insertRowBelow,
                "| Tree | Height |\n| ---- | ------ |\n| Oak  | 20     |\n|      |        |\n| Pine | 35     |",
                [2, 0]
            ),
            (
                .insertColumnLeft,
                "| Tree |     | Height |\n| ---- | --- | ------ |\n| Oak  |     | 20     |\n| Pine |     | 35     |",
                [
                    1,
                    1
                ]
            ),
            (
                .insertColumnRight,
                "| Tree | Height |     |\n| ---- | ------ | --- |\n| Oak  | 20     |     |\n| Pine | 35     |     |",
                [
                    1,
                    2
                ]
            ),
            (.moveRowDown, "| Tree | Height |\n| ---- | ------ |\n| Pine | 35     |\n| Oak  | 20     |", [2, 1]),
            (.moveColumnLeft, "| Height | Tree |\n| ------ | ---- |\n| 20     | Oak  |\n| 35     | Pine |", [1, 0]),
            (.deleteRow, "| Tree | Height |\n| ---- | ------ |\n| Pine | 35     |", [1, 1]),
            (.deleteColumn, "| Tree |\n| ---- |\n| Oak  |\n| Pine |", [1, 0])
        ]
        for (command, source, cell) in expected {
            let controller = editor(table)
            try open(1, 1, in: controller)
            controller.perform(command)
            XCTAssertEqual(controller.source, source, "\(command)")
            XCTAssertEqual(try position(in: controller), cell, "\(command)")
            XCTAssertEqual(controller.activeCellField?.isFirstResponder, true, "\(command)")

            let field = try XCTUnwrap(controller.activeCellField)
            field.goThroughHistory(redo: false)
            XCTAssertEqual(controller.source, table, "\(command) goes back in one step")
            XCTAssertEqual(try position(in: controller), [1, 1], "\(command)")
            try XCTUnwrap(controller.activeCellField).goThroughHistory(redo: true)
            XCTAssertEqual(controller.source, source, "\(command) again")
            XCTAssertEqual(try position(in: controller), cell, "\(command) again")
        }
    }

    func testAlignmentIsMarkedAndGoesAwayWhenChosenAgain() throws {
        let controller = editor(table)
        try open(2, 1, in: controller)
        controller.perform(MarkdownTableCommand.alignRight)
        XCTAssertTrue(controller.source.contains("| ---- | -----: |"), controller.source)
        XCTAssertEqual(controller.activeCellField?.context?.alignment, .right)
        XCTAssertEqual(try position(in: controller), [2, 1])
        controller.perform(MarkdownTableCommand.alignRight)
        XCTAssertEqual(controller.source, table)
    }

    func testWhatTheTableDoesNotAllowIsNotOffered() throws {
        let controller = editor(table)
        try open(0, 0, in: controller)
        let header = try XCTUnwrap(controller.activeCellField?.context)
        for command in [MarkdownTableCommand.insertRowAbove, .deleteRow, .moveRowUp, .moveRowDown, .moveColumnLeft] {
            XCTAssertFalse(controller.allows(command, in: header), "\(command)")
            controller.perform(command)
            XCTAssertEqual(controller.source, table, "\(command)")
        }
        for command in [MarkdownTableCommand.insertRowBelow, .deleteColumn, .moveColumnRight, .deleteTable] {
            XCTAssertTrue(controller.allows(command, in: header), "\(command)")
        }
    }

    func testTypingInTheCellIsKeptAndGoesBackOnItsOwn() throws {
        let controller = editor(table)
        try open(1, 1, in: controller)
        controller.activeCellField?.insertText(" m")
        controller.perform(MarkdownTableCommand.insertRowBelow)
        XCTAssertTrue(controller.source.contains("| Oak  | 20 m   |\n|      |        |"), controller.source)
        try XCTUnwrap(controller.activeCellField).goThroughHistory(redo: false)
        XCTAssertEqual(controller.source, table.replacingOccurrences(of: "20  ", with: "20 m"))
        try XCTUnwrap(controller.activeCellField).goThroughHistory(redo: false)
        XCTAssertEqual(controller.source, table)
    }

    func testDeletingTheTableLeavesTheTextAroundIt() throws {
        let source = "Before\n\n\(table)\n\nAfter"
        let controller = editor(source)
        try open(1, 0, in: controller, at: 8)
        controller.perform(MarkdownTableCommand.deleteTable)
        XCTAssertEqual(controller.source, "Before\n\nAfter")
        XCTAssertNil(controller.activeCellField)
        XCTAssertTrue(controller.textView.isFirstResponder)
        XCTAssertEqual(controller.textView.selectedRange, NSRange(location: 8, length: 0))
        controller.textView.undoManager?.undo()
        XCTAssertEqual(controller.source, source)
    }

    func testAQuotedTableKeepsItsQuote() throws {
        let quoted = table.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
        let controller = editor("Before\n\n" + quoted)
        try open(1, 1, in: controller, at: 10)
        controller.perform(MarkdownTableCommand.insertRowBelow)
        XCTAssertTrue(
            controller.source.contains("> | Oak  | 20     |\n> |      |        |\n> | Pine"),
            controller.source
        )
        XCTAssertEqual(try position(in: controller), [2, 0])
        controller.perform(MarkdownTableCommand.deleteColumn)
        XCTAssertTrue(
            controller.source
                .hasSuffix("> | Height |\n> | ------ |\n> | 20     |\n> |        |\n> | 35     |")
        )
    }

    /// Left and right are what the person sees.
    func testATableThatRunsRightToLeftIsMirrored() throws {
        let source = "| شجرة | ارتفاع |\n| --- | --- |\n| بلوط | صنوبر |"
        let controller = editor(source)
        try open(1, 0, in: controller)
        controller.perform(MarkdownTableCommand.insertColumnLeft)
        XCTAssertEqual(try position(in: controller), [1, 1], "The new column follows the first one")
        controller.perform(MarkdownTableCommand.moveColumnRight)
        XCTAssertEqual(try position(in: controller), [1, 0])
    }

    func testWordsInACellGetTheirStyles() throws {
        let controller = editor(table)
        try open(1, 0, in: controller)
        let field = try XCTUnwrap(controller.activeCellField)
        field.selectedRange = NSRange(location: 0, length: 3)
        field.toggle(.bold)
        XCTAssertEqual(field.text, "**Oak**")
        XCTAssertEqual(field.inlineStyles, [.bold])
        field.toggle(.bold)
        XCTAssertEqual(field.text, "Oak")
        controller.commitPendingInput()
        XCTAssertEqual(controller.source, table)
    }
}

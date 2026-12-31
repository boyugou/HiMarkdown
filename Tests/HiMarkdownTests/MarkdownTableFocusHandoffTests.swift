import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableFocusHandoffTests: XCTestCase {
    private let grid = "| Name | Value |\n| --- | --- |\n| Alpha | 1 |\n| 猫 | 2 |"

    func testKeyImmediatelyAfterClickNeverReplacesTheSelectionInTheDocument() async throws {
        for suffix in ["", "\n\nKeep this."] {
            try await withTable(suffix: suffix) { host in
                let view = host.container.textView
                if !suffix.isEmpty { view.setSelectedRange((view.string as NSString).range(of: "Keep this.")) }
                try click(row: 1, column: 0, in: host)
                try typeSeven(in: host)
                let field = try XCTUnwrap(view.activeTableCellField)
                await nextTurn()
                XCTAssertTrue(field === view.activeTableCellField)
                XCTAssertEqual((host.window.firstResponder as? MarkdownTableNativeFieldEditor)?.string, "Alpha7")
                view.dismissTableCellEditor(commit: true)
                XCTAssertEqual(view.string, grid.replacingOccurrences(of: "Alpha", with: "Alpha7") + suffix)
            }
        }
    }

    func testTwoClicksAndAKeyUseTheLastCellEvenWhenTheFirstHasAnUnsavedDraft() async throws {
        for writesFirst in [false, true] {
            try await withTable { host in
                let view = host.container.textView
                try click(row: 1, column: 0, in: host)
                if writesFirst {
                    await nextTurn()
                    try typeSeven(in: host)
                }
                try click(row: 2, column: 1, in: host)
                try typeSeven(in: host)
                await nextTurn()
                XCTAssertEqual((host.window.firstResponder as? MarkdownTableNativeFieldEditor)?.string, "27")
                view.dismissTableCellEditor(commit: true)
                let first = writesFirst ? grid.replacingOccurrences(of: "Alpha", with: "Alpha7") : grid
                XCTAssertEqual(view.string, first.replacingOccurrences(of: "2 |", with: "27 |"))
            }
        }
    }

    func testLeavingTheDocumentBeforeTheFieldOpensDoesNotTakeFocusBack() async throws {
        try await withTable { host in
            try click(row: 1, column: 0, in: host)
            XCTAssertTrue(host.window.makeFirstResponder(nil))
            await nextTurn()
            XCTAssertNil(host.container.textView.activeTableCellField)
            XCTAssertEqual(host.container.textView.string, grid)
        }
    }

    func testTextInputWithoutAKeyUsesTheCellAndLeavesBodyTextIntact() async throws {
        let insertion = NSRange(location: NSNotFound, length: 0)
        for compose in [false, true] {
            try await withTable(suffix: "\n\nUnchanged.") { host in
                let view = host.container.textView
                try click(row: 2, column: 0, in: host)
                if compose {
                    view.setMarkedText(
                        "mao",
                        selectedRange: NSRange(location: 3, length: 0),
                        replacementRange: insertion
                    )
                    let input = try XCTUnwrap(host.window.firstResponder as? MarkdownTableNativeFieldEditor)
                    XCTAssertTrue(input.hasMarkedText())
                    XCTAssertFalse(view.hasMarkedText())
                    await nextTurn()
                    XCTAssertTrue(host.window.firstResponder === input)
                    XCTAssertTrue(input.hasMarkedText(), input.string)
                    input.insertText("猫", replacementRange: insertion)
                } else {
                    view.insertText("猫", replacementRange: insertion)
                }
                XCTAssertEqual(view.string, grid + "\n\nUnchanged.")
                view.dismissTableCellEditor(commit: true)
                XCTAssertEqual(view.string, grid.replacingOccurrences(of: "猫", with: "猫猫") + "\n\nUnchanged.")
            }
        }
    }

    func testSwitchingToSourceImmediatelyKeepsTheClickedCellAsTheTypingTarget() async throws {
        try await withTable(suffix: "\n\nText") { host in
            let view = host.container.textView
            view.setSelectedRange((view.string as NSString).range(of: "Text"))
            try click(row: 1, column: 0, in: host)
            host.container.sourceCodeMode = true
            XCTAssertNil(view.activeTableCellField)
            XCTAssertTrue(host.window.firstResponder === view)
            try typeSeven(in: host)
            await nextTurn()
            XCTAssertEqual(view.string, grid.replacingOccurrences(of: "Alpha", with: "Alpha7") + "\n\nText")
        }
    }

    func testExplicitDocumentRangeStillCancelsThePendingCell() async throws {
        try await withTable(suffix: "\n\nText") { host in
            let view = host.container.textView
            try click(row: 2, column: 0, in: host)
            view.insertText("Body", replacementRange: (view.string as NSString).range(of: "Text"))
            await nextTurn()
            XCTAssertNil(view.activeTableCellField)
            XCTAssertEqual(view.string, grid + "\n\nBody")
        }
    }

    private func withTable(
        suffix: String = "", _ test: @MainActor (MarkdownTextViewFocusedEditor) async throws -> Void
    ) async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let source = grid + suffix
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        defer { withExtendedLifetime(coordinator) {} }
        let view = host.container.textView
        view.delegate = coordinator
        host.container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        await nextTurn()
        host.container.forceVisibleTextLayout()
        try await test(host)
    }

    private func click(row: Int, column: Int, in host: MarkdownTextViewFocusedEditor) throws {
        let view = host.container.textView
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: row, displayColumn: column))
        let point = NSPoint(x: cell.cellFrame.maxX - 10, y: cell.cellFrame.midY)
        _ = try XCTUnwrap(view.tableCellEditContext(at: point))
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ))
        view.mouseDown(with: event)
    }

    private func typeSeven(in host: MarkdownTextViewFocusedEditor) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: host.window.windowNumber,
            context: nil, characters: "7", charactersIgnoringModifiers: "7", isARepeat: false, keyCode: 26
        ))
        try XCTUnwrap(host.window.firstResponder as? NSTextView).keyDown(with: event)
    }

    private func nextTurn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }
}

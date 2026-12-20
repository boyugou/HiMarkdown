import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableContextMenuInteractionTests: XCTestCase {
    func testRightClickTargetsTheRenderedBodyRowWithoutSelectingSource() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "Intro\n\n| Key | Value |\n| --- | --- |\n| First | 1 |\n| Second | 2 |\n\nAfter"
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let carrier = (source as NSString).range(of: "| Key").location
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: carrier, displayRow: 2, displayColumn: 1))
        let selection = view.selectedRange()
        let menu = try tableMenu(
            in: view,
            hostWindow: host.window,
            point: NSPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)
        )
        XCTAssertEqual(view.selectedRange(), selection)
        XCTAssertNil(view.activeTableCellField)
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect
        let capture = grid.insetBy(dx: -12, dy: -10)
        try captureAffordance(view, rect: capture, name: "table-context-row-before")
        try choose("Delete Row", from: menu)
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "| Second | 2 |\n", with: ""))
        container.applyMarkdownRendering(preservingSelection: true)
        try captureAffordance(view, rect: capture, name: "table-context-row-after")
        view.undoManager?.undo()
        XCTAssertEqual(view.string, source)
    }

    func testRightClickOnAnotherTableKeepsTheEarlierCellDraftAndUsesTheClickedColumn() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "| Earlier | Note |\n| --- | --- |\n| Original | Keep |\n\n"
            + "| Later | Value |\n| --- | --- |\n| A | 7 |\n\nAfter"
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        input.insertText("A longer draft", replacementRange: NSRange(location: 0, length: input.string.utf16.count))

        let carrier = (source as NSString).range(of: "| Later").location
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: carrier, displayRow: 1, displayColumn: 1))
        let menu = try tableMenu(
            in: view,
            hostWindow: host.window,
            point: NSPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)
        )
        XCTAssertEqual(view.string, source, "opening the menu keeps the draft live")
        XCTAssertTrue(host.window.firstResponder === input)
        try choose("Delete Column", from: menu)
        XCTAssertTrue(view.string.contains("| A longer draft | Keep |"))
        XCTAssertTrue(view.string.contains("| Later |\n"))
        XCTAssertTrue(view.string.contains("| A |\n"))
        XCTAssertFalse(view.string.contains("Value"))
        XCTAssertTrue(view.string.hasSuffix("After"))
        XCTAssertTrue(host.window.firstResponder === view)
    }

    func testNativeCellContextMenuActsOnTheActiveQuotedDraft() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "> | Key | Note |\n> | --- | --- |\n> | First | X |\n> | Second | Y |"
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 2, displayRow: 2, displayColumn: 0))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        input.insertText("Draft", replacementRange: NSRange(location: 0, length: input.string.utf16.count))
        let menu = try tableMenu(
            in: input,
            hostWindow: host.window,
            point: NSPoint(x: input.visibleRect.midX, y: input.visibleRect.midY)
        )
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(view.string, source)
        try choose("Move Row Up", from: menu)

        XCTAssertEqual(view.string, "> | Key | Note |\n> | --- | --- |\n> | Draft | Y |\n> | First | X |")
        let moved = try XCTUnwrap(view.activeTableCellField)
        XCTAssertEqual(moved.editContext?.displayRow, 1)
        XCTAssertTrue(host.window.firstResponder === moved.currentEditor())
    }

    func testPaddedCellTargetsBothItsDisplayedRowAndItsDisplayedColumn() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "Intro\n\n| A | B | C |\n| --- | --- | --- |\n| a | b |\n| d | e | f |\n\nAfter"
        let carrier = (source as NSString).range(of: "| A").location
        for (action, expected) in [
            ("Move Column Left", "| A | C | B |\n| --- | --- | --- |\n| a |  | b |\n| d | f | e |"),
            ("Delete Row", "| A | B | C |\n| --- | --- | --- |\n| d | e | f |")
        ] {
            container.updateText(source)
            container.layoutSubtreeIfNeeded()
            container.finalizeDeferredWidthTracking()
            let cell = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: carrier,
                displayRow: 1,
                displayColumn: 2
            ))
            let menu = try tableMenu(
                in: view,
                hostWindow: host.window,
                point: NSPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)
            )
            try choose(action, from: menu)
            XCTAssertEqual(view.string, "Intro\n\n" + expected + "\n\nAfter")
        }
    }

    func testMenuBesideRenderedTableHasNoStructuralCommands() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "| Key | Value |\n| --- | --- |\n| A | 1 |\n\nAfter"
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: 0)).rect
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        let point = NSPoint(x: grid.minX - 5, y: cell.cellFrame.midY)
        XCTAssertNotNil(view.renderedTableCarrierBeside(point))
        let menu = try tableMenu(in: view, hostWindow: host.window, point: point)
        XCTAssertNil(menu.items.first { $0.title == L("Delete Row") })
        XCTAssertEqual(view.string, source)
    }

    func testUnavailableStructuralCommandKeepsTheLiveDraft() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "| A | B |\n| --- | --- |\n| First | 1 |"
        host.container.updateText(source)
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Pending", replacementRange: NSRange(location: 0, length: input.string.utf16.count))
        let menu = try tableMenu(
            in: input,
            hostWindow: host.window,
            point: NSPoint(x: input.visibleRect.midX, y: input.visibleRect.midY)
        )
        try choose("Move Row Up", from: menu)
        XCTAssertEqual(view.string, source)
        XCTAssertTrue(view.activeTableCellField === field)
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(input.string, "Pending")
    }

    func testMenuCannotEditAnotherTabWithIdenticalMarkdown() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "| Key | Value |\n| --- | --- |\n| A | 1 |"
        container.installDocumentSession(UUID())
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        let menu = try tableMenu(
            in: view,
            hostWindow: host.window,
            point: NSPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)
        )
        container.installDocumentSession(UUID())
        container.updateText(source)
        try choose("Delete Row", from: menu)
        XCTAssertEqual(view.string, source)
    }

    private func tableMenu(in view: NSTextView, hostWindow: NSWindow, point: NSPoint) throws -> NSMenu {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: hostWindow.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ))
        let menu = try XCTUnwrap(view.menu(for: event))
        return menu.items.first(where: { $0.title == L("Table") })?.submenu ?? menu
    }

    private func choose(_ title: String, from menu: NSMenu) throws {
        let item = try XCTUnwrap(menu.items.first { $0.title == L(title) })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }
}

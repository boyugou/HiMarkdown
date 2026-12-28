import AppKit
import XCTest
@testable import HiMarkdown

/// A document that goes to another window is always in exactly one of them.
final class DocumentMoveBetweenWindowsTests: HiddenWindowsTestCase {
    func testADocumentStaysWhenItsNewWindowClosesDuringASave() async throws {
        let (source, _, b, id) = try await twoTabs()
        app.disk.holdNextSave(of: b)
        try app.type(" one", in: source)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }
        try app.type(" two", in: source)

        let target = try await openWaitingWindow(for: id)
        XCTAssertTrue(source.has(id), "it waits for the save in its old window")
        XCTAssertTrue(try app.close(target))
        app.disk.letGo(b)

        try await app.wait("the old window goes on saving") { self.app.text(of: b) == "Second one two" }
        XCTAssertEqual(source.names, ["a.md", "b.md"])
        XCTAssertEqual(app.windows.windows.count, 1)
    }

    func testADocumentThatIsBeingSavedArrivesWithWhatWasTypedMeanwhile() async throws {
        let (source, _, b, id) = try await twoTabs()
        app.disk.holdNextSave(of: b)
        try app.type(" one", in: source)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }

        let target = try await openWaitingWindow(for: id)
        try app.type(" two", in: source)
        try await app.waitForDebounce()
        XCTAssertEqual(app.disk.savesBegun, ["b.md"], "no second save begins before the document has moved")
        app.disk.letGo(b)

        try await app.wait("the document arrives") { target.texts == ["Second one two"] }
        XCTAssertEqual(source.names, ["a.md"])
        try await app.wait("its new window saves it") { self.app.text(of: b) == "Second one two" }
        XCTAssertEqual(app.reports, [])
    }

    func testADocumentOnItsWayLeavesAWindowThatCloses() async throws {
        let (source, _, b, id) = try await twoTabs()
        app.disk.holdNextSave(of: b)
        try app.type(" one", in: source)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }
        let target = try await openWaitingWindow(for: id)

        XCTAssertFalse(try app.close(source), "the window waits for the save")
        app.disk.letGo(b)
        try await app.wait("the old window is closed") { self.app.windows.windows.count == 1 }
        XCTAssertEqual(target.texts, ["Second one"])
        XCTAssertEqual(app.askedAboutUnsavedChanges, [], "the document was not closed with its old window")
    }

    func testAnUnsavedDraftMovesWithItsRecoveryDraft() async throws {
        let (source, _, _, _) = try await twoTabs()
        app.command(.newHiMarkdownDocument, in: source)
        try await app.wait("the new tab is empty") {
            try source.documents.count == 3 && self.app.editor(in: source).string.isEmpty
        }
        try app.type("Draft", in: source)
        let target = try await app.open(.document(try XCTUnwrap(source.active?.sessionID)), showing: ["Untitled.md"])
        try await app.wait("the draft arrives") { target.texts == ["Draft"] }
        try app.type(" more", in: target)
        try await app.wait("the draft on disk follows") {
            try self.app.recovery.loadAllRecoveryDrafts().map(\.text) == ["Draft more"]
        }

        XCTAssertTrue(try app.close(source))
        XCTAssertEqual(app.askedAboutUnsavedChanges, [], "the old window has nothing to do with it")
        try await app.waitForDebounce()
        XCTAssertEqual(try app.recovery.loadAllRecoveryDrafts().map(\.text), ["Draft more"])

        app.unsavedChanges = [.discard]
        XCTAssertTrue(try app.close(target))
        XCTAssertEqual(app.askedAboutUnsavedChanges, ["Draft more"])
        try await app.waitForDebounce()
        XCTAssertEqual(try app.recovery.loadAllRecoveryDrafts().map(\.text), [], "nothing brings it back")
    }

    func testAnOpenTableCellMovesWithItsDocument() async throws {
        let table = "# T\n\n| Item | Status |\n| --- | --- |\n| Map | Pending |\n\nEnd."
        let (source, _, b, id) = try await twoTabs("First", table)
        let cell = try openCell(in: source, table)
        cell.insertText("Checking", replacementRange: NSRange(location: 0, length: 7))
        XCTAssertEqual(source.active?.text, table, "the cell is not confirmed yet")

        let target = try await app.open(.document(id), showing: ["b.md"])
        XCTAssertTrue(target.active?.text.contains("Checking") == true)
        XCTAssertEqual(source.texts, ["First"])
        try await app.wait("the cell is saved") { self.app.text(of: b)?.contains("Checking") == true }
    }

    func testAConflictStaysAConflictInTheNewWindow() async throws {
        let (source, _, b, id) = try await twoTabs()
        try app.type(" mine", in: source)
        try "Second, theirs".write(to: b, atomically: true, encoding: .utf8)
        try await app.waitForDebounce()
        let target = try await app.open(.document(id), showing: ["b.md"])
        try app.type(" too", in: target)
        try await app.waitForDebounce()
        XCTAssertEqual(app.text(of: b), "Second, theirs", "the text of the other app is not overwritten")
        XCTAssertEqual(target.texts, ["Second mine too"])
    }

    /// The document stays in its old window while it is being saved.
    private func openWaitingWindow(for id: UUID) async throws -> DocumentWindow {
        let window = try await app.open(.document(id), showing: ["Untitled.md"])
        try await app.wait("the new window has asked for the document") { self.app.windows.fileWork.holds(id) }
        return window
    }

    private func openCell(in window: DocumentWindow, _ source: String) throws -> NSTextView {
        let view = try app.editor(in: window)
        let container = try XCTUnwrap(window.positions.editor)
        container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        let context = try XCTUnwrap(view.makeTableCellContext(
            carrierLocation: (source as NSString).range(of: "| Item").location, displayRow: 1, displayColumn: 1
        ))
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: view, context: context)
        view.addSubview(field)
        XCTAssertTrue(window.window?.makeFirstResponder(field) == true)
        return try XCTUnwrap(field.currentEditor() as? NSTextView)
    }
}

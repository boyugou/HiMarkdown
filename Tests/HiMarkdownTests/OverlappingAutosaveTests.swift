import XCTest
@testable import HiMarkdown

@MainActor
final class OutgoingTabAutosaveTests: HiddenWindowsTestCase {
    func testSwitchingImmediatelyAfterTypingKeepsTheLastEdit() async throws {
        let (window, _, file, _) = try await twoTabs()
        try app.type(" one", in: window)
        app.command(.switchToPreviousHiMarkdownTab, in: window)

        try await app.waitUntilSaved("Second one", at: file, by: window)
        XCTAssertEqual(window.names, ["a.md", "b.md"])
        XCTAssertEqual(try app.editor(in: window).string, "First")
        XCTAssertEqual(window.texts, ["First", "Second one"])
        XCTAssertEqual(app.text(of: file), "Second one")
    }

    func testUndoOnAnOutgoingTabRemainsRecoverableAfterAnExternalChange() async throws {
        let (window, _, file, session) = try await twoTabs()
        app.disk.holdNextSave(of: file)
        defer { app.disk.letGo(file) }
        try app.type(" one", in: window)
        try await app.wait("the first write landed") {
            self.app.disk.saving == ["b.md"] && self.app.text(of: file) == "Second one"
        }
        let editor = try app.editor(in: window)
        try XCTUnwrap(editor.undoManager).undo()
        XCTAssertEqual(editor.string, "Second")
        app.command(.switchToPreviousHiMarkdownTab, in: window)
        try await app.waitForDebounce()

        try Data("external".utf8).write(to: file)
        app.disk.letGo(file)
        try await app.wait("the save advanced the background tab's baseline") {
            window.documents.last?.savedText == "Second one"
        }
        try await app.wait("the outgoing tab's undo is recoverable") {
            try self.app.recovery.loadAllRecoveryDrafts().first { $0.sessionID == session }?.text == "Second"
        }
        XCTAssertEqual(window.active?.displayName, "a.md")
        XCTAssertEqual(window.texts, ["First", "Second"])
        XCTAssertEqual(app.text(of: file), "external")
        let drafts = try app.recovery.loadAllRecoveryDrafts()
        XCTAssertEqual(drafts.first { $0.sessionID == session }?.text, "Second")
    }
}

/// The write has reached disk but its callback is still queued when the
/// user types again. Exercise both a debounce tick and a scene deactivation.
@MainActor
final class OverlappingAutosaveTests: XCTestCase {
    func testAnotherEditInABackgroundTabUsesTheFirstWritesBaseline() throws {
        try check(before: "Original", first: "First", latest: "Latest")
        try check(before: "a\r\nb\n", first: "a\nb\n", latest: "a\nb\nc")
    }

    func testUndoWhileSavingWritesTheOldTextBackToDisk() throws {
        try check(before: "Original", first: "Changed", latest: "Original")
    }

    func testTheSameEditOnlyNeedsOneWrite() throws {
        try check(before: "Original", first: "Changed", latest: "Changed")
    }

    func testTheFirstUntitledSaveAlsoProtectsAnExternalEdit() throws {
        try check(before: nil, first: "Draft", latest: "Last edit")
        try check(before: nil, first: "Draft", latest: "Last edit", external: "Edited elsewhere")
    }

    func testAnOutsideWriteBetweenTwoAutosavesStillWins() throws {
        try check(before: "Original", first: "First", latest: "Last edit", external: "Edited elsewhere")
    }

    private func check(before: String?, first: String, latest: String, external: String? = nil) throws {
        for flush in [false, true] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
            defer { try? FileManager.default.removeItem(at: url) }
            let service = MarkdownFileService()
            if let before { try Data(before.utf8).write(to: url) }
            var workspace = MarkdownDocumentWorkspace(initial: before == nil ? .empty : try service.load(url))
            let session = workspace.activeDocumentID
            let deliveries = DelayedDeliveries()
            let scheduler = AutoSaveScheduler(schedule: { $0() }, io: deliveries.io)
            var written: [String] = []
            var conflicts = 0
            func edit(_ text: String) {
                workspace.activeDocument.text = text
                scheduler.requestAutoSave(workspace.activeDocument, allowsUntitledDocuments: true, write: { snapshot in
                    DocumentAutoSaveController(
                        saveDocument: MarkdownFileService().save, untitledAutosaveURL: { _ in url }
                    ).autoSave(snapshot)
                }, applyResult: { original, result in
                    XCTAssertNil(result.alert)
                    if let saved = result.document {
                        written.append(saved.text)
                        workspace.applyAutoSaved(saved) {
                            DocumentAutoSaveController(saveDocument: service.save).shouldApply(saved, to: $0)
                        }
                    } else {
                        XCTAssertNotNil(result.externalChange)
                        XCTAssertEqual(original.savedText, first)
                        XCTAssertEqual(original.fileURL, url)
                        conflicts += 1
                    }
                })
            }
            edit(first)
            XCTAssertEqual(try Data(contentsOf: url), Data(first.utf8))
            XCTAssertTrue(scheduler.isWriting(sessionID: session))
            if let external { try Data(external.utf8).write(to: url) }
            edit("Intermediate")
            edit(latest)
            workspace.addNew()
            if flush {
                scheduler.flushPendingAutoSave()
                XCTAssertEqual(try Data(contentsOf: url), Data((external ?? latest).utf8))
                XCTAssertFalse(scheduler.isWriting(sessionID: session))
            }
            deliveries.run()
            let tab = try XCTUnwrap(workspace.documents.first { $0.sessionID == session })
            XCTAssertEqual(try Data(contentsOf: url), Data((external ?? latest).utf8))
            XCTAssertEqual(written, first == latest || external != nil ? [first] : [first, latest])
            XCTAssertEqual(conflicts, external == nil ? 0 : 1)
            XCTAssertEqual(tab.text, latest)
            XCTAssertEqual(tab.savedText, external == nil ? latest : first)
            XCTAssertEqual(tab.isDirty, external != nil)
            XCTAssertEqual(tab.fileURL, url)
            XCTAssertTrue(workspace.activeDocument.text.isEmpty)
            XCTAssertFalse(scheduler.isWriting(sessionID: session))
        }
    }
}

@MainActor
private final class DelayedDeliveries {
    private var work: [@MainActor @Sendable () -> Void] = []

    var io: AutoSaveIO {
        AutoSaveIO(enqueue: { $0() }, barrier: {}, deliverOnMain: { [weak self] action in
            MainActor.assumeIsolated { self?.work.append(action) }
        })
    }

    func run() {
        for _ in 0..<8 where !work.isEmpty { work.removeFirst()() }
        XCTAssertTrue(work.isEmpty)
    }
}

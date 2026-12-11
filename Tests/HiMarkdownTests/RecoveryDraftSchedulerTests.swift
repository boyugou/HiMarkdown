import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class RecoveryDraftSchedulerTests: XCTestCase {
    func testCoalescesMultipleRecoveryWritesForTheSameSession() {
        var scheduled: (() -> Void)?
        var persistedSessions: [UUID] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })
        let sessionID = UUID()

        scheduler.requestPersistence(for: sessionID) {
            persistedSessions.append($0)
        }
        scheduler.requestPersistence(for: sessionID) {
            persistedSessions.append($0)
        }
        scheduler.requestPersistence(for: sessionID) {
            persistedSessions.append($0)
        }

        XCTAssertTrue(persistedSessions.isEmpty)

        scheduled?()

        XCTAssertEqual(persistedSessions, [sessionID])
    }

    func testPersistsEveryPendingDocumentInOneDebounceWindow() {
        var scheduled: (() -> Void)?
        var persistedSessions: [UUID] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })

        let first = UUID()
        let second = UUID()
        scheduler.requestPersistence(for: first) {
            persistedSessions.append($0)
        }
        scheduler.requestPersistence(for: second) {
            persistedSessions.append($0)
        }

        scheduled?()

        XCTAssertEqual(persistedSessions, [first, second])
    }

    func testAllowsNewPersistenceAfterScheduledWriteRuns() {
        var scheduledActions: [() -> Void] = []
        var persistedSessions: [UUID] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduledActions.append(action)
        })

        let first = UUID()
        let second = UUID()
        scheduler.requestPersistence(for: first) {
            persistedSessions.append($0)
        }
        scheduledActions.removeFirst()()

        scheduler.requestPersistence(for: second) {
            persistedSessions.append($0)
        }
        scheduledActions.removeFirst()()

        XCTAssertEqual(persistedSessions, [first, second])
    }

    func testFlushPersistsTheCurrentDocumentInsteadOfAFormerDraft() throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CrashRecoveryStore(directory: folder)
        var scheduled: (() -> Void)?
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })
        var workspace = MarkdownDocumentWorkspace(initial: document(displayName: "Untitled.md"))
        let draft = workspace.activeDocument
        try store.storeRecoveryDraft(for: draft)

        // A callback can still queue the session after Save As has cleared
        // the old draft, while the editor is publishing its previous value.
        let savedURL = folder.appendingPathComponent("Saved.md")
        let result = DocumentSaveAsController(saveDocument: MarkdownFileService().save)
        var saved = draft
        XCTAssertTrue(result.saveAs(&saved, selectedURL: savedURL).didSave)
        workspace.replaceDocument(sessionID: draft.sessionID, with: saved)
        try store.clearRecoveryDraft(sessionID: draft.sessionID)
        scheduler.requestPersistence(for: draft.sessionID) { id in
            guard let current = workspace.documents.first(where: { $0.sessionID == id }) else {
                return XCTFail("The saved session should still be open.")
            }
            XCTAssertEqual(current, saved)
            do {
                try store.storeRecoveryDraft(for: current)
            } catch {
                XCTFail("Updating the recovery state failed: \(error)")
            }
        }

        scheduler.flushPendingPersistence()
        scheduled?()

        XCTAssertTrue(try store.loadAllRecoveryDrafts().isEmpty)
        XCTAssertEqual(try String(contentsOf: savedURL, encoding: .utf8), draft.text)
    }

    func testCancelledSessionIsNotFlushed() {
        var scheduled: (() -> Void)?
        var persistedSessions: [UUID] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })
        let discardedID = UUID()
        let keptID = UUID()

        scheduler.requestPersistence(for: discardedID) {
            persistedSessions.append($0)
        }
        scheduler.requestPersistence(for: keptID) {
            persistedSessions.append($0)
        }
        // The discarded document's draft was just deleted; cancelling its pending
        // snapshot must keep the debounce flush from resurrecting it.
        scheduler.cancelPendingPersistence(for: discardedID)

        scheduled?()

        XCTAssertEqual(persistedSessions, [keptID])
    }

    private func document(displayName: String) -> MarkdownDocument {
        MarkdownDocument(
            displayName: displayName,
            text: "# \(displayName)\nUnsaved\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
    }
}

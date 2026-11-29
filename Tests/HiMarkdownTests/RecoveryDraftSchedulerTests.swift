import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class RecoveryDraftSchedulerTests: XCTestCase {
    func testCoalescesMultipleRecoveryWritesForSameDocumentIntoLatestDocument() {
        var scheduled: (() -> Void)?
        var persistedDocuments: [MarkdownDocument] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })
        let sessionID = UUID()

        scheduler.requestPersistence(document(sessionID: sessionID, displayName: "First.md")) {
            persistedDocuments.append($0)
        }
        scheduler.requestPersistence(document(sessionID: sessionID, displayName: "Second.md")) {
            persistedDocuments.append($0)
        }
        scheduler.requestPersistence(document(sessionID: sessionID, displayName: "Latest.md")) {
            persistedDocuments.append($0)
        }

        XCTAssertTrue(persistedDocuments.isEmpty)

        scheduled?()

        XCTAssertEqual(persistedDocuments.map(\.displayName), ["Latest.md"])
    }

    func testPersistsEveryPendingDocumentInOneDebounceWindow() {
        var scheduled: (() -> Void)?
        var persistedDocuments: [MarkdownDocument] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })

        scheduler.requestPersistence(document(displayName: "First.md")) {
            persistedDocuments.append($0)
        }
        scheduler.requestPersistence(document(displayName: "Second.md")) {
            persistedDocuments.append($0)
        }

        scheduled?()

        XCTAssertEqual(persistedDocuments.map(\.displayName), ["First.md", "Second.md"])
    }

    func testAllowsNewPersistenceAfterScheduledWriteRuns() {
        var scheduledActions: [() -> Void] = []
        var persistedDocuments: [MarkdownDocument] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduledActions.append(action)
        })

        scheduler.requestPersistence(document(displayName: "First.md")) {
            persistedDocuments.append($0)
        }
        scheduledActions.removeFirst()()

        scheduler.requestPersistence(document(displayName: "Second.md")) {
            persistedDocuments.append($0)
        }
        scheduledActions.removeFirst()()

        XCTAssertEqual(persistedDocuments.map(\.displayName), ["First.md", "Second.md"])
    }

    func testFlushPersistsPendingLatestDocumentImmediately() {
        var scheduled: (() -> Void)?
        var persistedDocuments: [MarkdownDocument] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })
        let sessionID = UUID()

        scheduler.requestPersistence(document(sessionID: sessionID, displayName: "First.md")) {
            persistedDocuments.append($0)
        }
        scheduler.requestPersistence(document(sessionID: sessionID, displayName: "Latest.md")) {
            persistedDocuments.append($0)
        }

        scheduler.flushPendingPersistence()
        scheduled?()

        XCTAssertEqual(persistedDocuments.map(\.displayName), ["Latest.md"])
    }

    func testCancelledSessionIsNotFlushed() {
        var scheduled: (() -> Void)?
        var persistedDocuments: [MarkdownDocument] = []
        let scheduler = RecoveryDraftScheduler(schedule: { action in
            scheduled = action
        })
        let discardedID = UUID()
        let keptID = UUID()

        scheduler.requestPersistence(document(sessionID: discardedID, displayName: "Discarded.md")) {
            persistedDocuments.append($0)
        }
        scheduler.requestPersistence(document(sessionID: keptID, displayName: "Kept.md")) {
            persistedDocuments.append($0)
        }
        // The discarded document's draft was just deleted; cancelling its pending
        // snapshot must keep the debounce flush from resurrecting it.
        scheduler.cancelPendingPersistence(for: discardedID)

        scheduled?()

        XCTAssertEqual(persistedDocuments.map(\.displayName), ["Kept.md"])
    }

    private func document(sessionID: UUID = UUID(), displayName: String) -> MarkdownDocument {
        MarkdownDocument(
            sessionID: sessionID,
            displayName: displayName,
            text: "# \(displayName)\nUnsaved\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
    }
}

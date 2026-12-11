import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class AppDocumentTerminationTests: XCTestCase {
    func testCancelOrFailedSaveInLaterWindowKeepsEarlierDraftAndBackingFile() throws {
        for decision: UnsavedChangesDecision in [.cancel, .save] {
            let first = try DiscardableWindowDocument()
            defer { first.removeTestDirectory() }
            let firstGuard = first.closeGuard { .discard }
            let second = try DiscardableWindowDocument()
            defer { second.removeTestDirectory() }
            let secondGuard = second.closeGuard {
                XCTAssertTrue(FileManager.default.fileExists(atPath: first.backingFile.path))
                XCTAssertEqual(try? first.store.loadRecoveryDraft()?.text, first.document.text)
                return decision
            }

            let app = AppDelegate(windowsForTermination: { [first.window, second.window] })
            withExtendedLifetime([firstGuard, secondGuard]) {
                XCTAssertEqual(app.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
            }

            XCTAssertEqual(try String(contentsOf: first.backingFile, encoding: .utf8), first.document.savedText)
            XCTAssertEqual(try first.store.loadRecoveryDraft()?.text, first.document.text)
            XCTAssertEqual(try second.store.loadRecoveryDraft()?.text, second.document.text)
        }
    }

    func testAllWindowsApproveBeforeDiscardRemovesAnyBackingFile() throws {
        let first = try DiscardableWindowDocument()
        defer { first.removeTestDirectory() }
        let second = try DiscardableWindowDocument()
        defer { second.removeTestDirectory() }
        let firstGuard = first.closeGuard { .discard }
        let secondGuard = second.closeGuard {
            XCTAssertTrue(FileManager.default.fileExists(atPath: first.backingFile.path))
            XCTAssertEqual(try? first.store.loadRecoveryDraft()?.sessionID, first.document.sessionID)
            return .discard
        }

        let app = AppDelegate(windowsForTermination: { [first.window, second.window] })
        withExtendedLifetime([firstGuard, secondGuard]) {
            XCTAssertEqual(app.applicationShouldTerminate(NSApplication.shared), .terminateNow)
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: first.backingFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.backingFile.path))
        XCTAssertNil(try first.store.loadRecoveryDraft())
        XCTAssertNil(try second.store.loadRecoveryDraft())
    }

    func testQuitHoldsAllWindowsAutosavesThroughPromptsAndResumesOnCancel() throws {
        let first = try DiscardableWindowDocument()
        defer { first.removeTestDirectory() }
        let second = try DiscardableWindowDocument()
        defer { second.removeTestDirectory() }
        var written: [UUID] = []
        for fixture in [first, second] {
            fixture.scheduler.requestAutoSave(
                fixture.document, write: { DocumentAutoSaveResult(document: $0, alert: nil) },
                applyResult: { document, _ in written.append(document.sessionID) }
            )
        }
        let firstGuard = first.closeGuard {
            // The app is free to service timers or deactivate while either
            // window's dialog is running.
            first.scheduler.flushPendingAutoSave()
            second.scheduler.flushPendingAutoSave()
            XCTAssertTrue(written.isEmpty)
            return .discard
        }
        let secondGuard = second.closeGuard {
            first.scheduler.flushPendingAutoSave()
            second.scheduler.flushPendingAutoSave()
            XCTAssertTrue(written.isEmpty)
            return .cancel
        }

        let app = AppDelegate(windowsForTermination: { [first.window, second.window] })
        withExtendedLifetime([firstGuard, secondGuard]) {
            XCTAssertEqual(app.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
        }

        first.scheduler.flushPendingAutoSave()
        second.scheduler.flushPendingAutoSave()
        XCTAssertEqual(written, [first.document.sessionID, second.document.sessionID])
    }
}

@MainActor
private struct DiscardableWindowDocument {
    let window = NSWindow()
    let scheduler = AutoSaveScheduler(schedule: { _ in })
    let document: MarkdownDocument
    let store: CrashRecoveryStore
    let backingFile: URL

    private let directory: URL

    init() throws {
        directory = try makeMarkdownTextViewTemporaryDirectory()
        backingFile = directory.appendingPathComponent("Untitled.md")
        store = CrashRecoveryStore(directory: directory.appendingPathComponent("Recovery"))
        try "# Original".write(to: backingFile, atomically: true, encoding: .utf8)
        document = MarkdownDocument(displayName: "Untitled.md", text: "# Edited", fileURL: backingFile,
                                    savedText: "# Original", loadedFileModificationDate: nil, isAutosavedUntitled: true)
        try store.storeRecoveryDraft(for: document)
    }

    func closeGuard(prompt: @escaping @MainActor () -> UnsavedChangesDecision) -> WindowCloseGuardDelegate {
        let cleanup = DiscardedDocumentCleanupController(
            clearRecoveryDraft: store.clearRecoveryDraft(sessionID:),
            shouldRemoveAutosavedUntitledFile: { $0 == backingFile }
        )
        let controller = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in prompt() },
            saveDocument: { _ in false },
            discardDocument: { cleanup.cleanupAfterDiscarding($0) == nil }
        )
        let guardDelegate = WindowCloseGuardDelegate(holdAutoSave: {
            scheduler.suspend()
            return scheduler.resume
        }, planClose: {
            controller.closePlan(for: [document])
        })
        window.delegate = guardDelegate
        return guardDelegate
    }

    func removeTestDirectory() {
        try? FileManager.default.removeItem(at: directory)
    }
}

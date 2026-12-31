import AppKit
import CoreFoundation
import XCTest
@testable import HiMarkdown

@MainActor
final class AutosaveCloseOrderingTests: XCTestCase {
    func testQuitWaitsForTheNewBackingURLBeforeDiscarding() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let delegate = fixture.makeCloseGuard()
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        let decision = expectation(description: "AppKit receives the deferred quit decision")
        let reply = WindowCloseGuardDelegate.requestApplicationClose([fixture.window]) { allowed in
            XCTAssertTrue(allowed)
            decision.fulfill()
        }
        XCTAssertEqual(reply, .terminateLater)
        XCTAssertFalse(fixture.didPrompt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.backingFile.path))

        fixture.unblock()
        await fulfillment(of: [decision], timeout: 10)
        withExtendedLifetime(delegate) {}

        XCTAssertTrue(fixture.didPrompt)
        XCTAssertEqual(fixture.document.fileURL?.standardizedFileURL, fixture.backingFile.standardizedFileURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.backingFile.path))
        XCTAssertNil(try fixture.store.loadRecoveryDraft())
    }

    func testQuitSupersedesAManualSaveStillWaitingForAutosave() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let delegate = fixture.makeCloseGuard()
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        fixture.scheduler.afterAutosaves(for: [fixture.document.sessionID]) {
            XCTFail("A queued Save must not present another panel after Quit takes over.")
        }
        let decision = expectation(description: "Quit waits for the autosave and owns the decision")
        XCTAssertEqual(WindowCloseGuardDelegate.requestApplicationClose([fixture.window]) { allowed in
            XCTAssertTrue(allowed)
            decision.fulfill()
        }, .terminateLater)

        fixture.unblock()
        await fulfillment(of: [decision], timeout: 10)
        withExtendedLifetime(delegate) {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.backingFile.path))
    }

    func testCancelingQuitKeepsAManualSaveWaitingForAutosave() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let delegate = fixture.makeCloseGuard(decision: .cancel)
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        let save = expectation(description: "The original Save resumes after Quit is canceled")
        fixture.scheduler.afterAutosaves(for: [fixture.document.sessionID]) {
            XCTAssertTrue(fixture.didPrompt)
            XCTAssertNotNil(fixture.document.fileURL)
            save.fulfill()
        }
        let decision = expectation(description: "Quit was canceled")
        XCTAssertEqual(WindowCloseGuardDelegate.requestApplicationClose([fixture.window]) { allowed in
            XCTAssertFalse(allowed)
            decision.fulfill()
        }, .terminateLater)

        fixture.unblock()
        await fulfillment(of: [decision, save], timeout: 10, enforceOrder: true)
        withExtendedLifetime(delegate) {}
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.backingFile.path))
    }

    func testManualSaveWaitsOutsideTheModalRunLoop() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let loop = CFRunLoopGetMain()
        fixture.start(onApply: { CFRunLoopStop(loop) })
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        var didSave = false
        let ready = expectation(description: "Save runs once the modal loop ends")
        fixture.scheduler.afterAutosaves(for: [fixture.document.sessionID]) {
            XCTAssertNotEqual(RunLoop.current.currentMode, .modalPanel)
            didSave = true
            ready.fulfill()
        }
        fixture.unblock()
        let mode = CFRunLoopMode(rawValue: RunLoop.Mode.modalPanel.rawValue as CFString)
        XCTAssertEqual(runModalMode(mode), .stopped)
        XCTAssertNotNil(fixture.document.fileURL)
        XCTAssertFalse(didSave)

        await fulfillment(of: [ready], timeout: 10)
    }

    func testWindowCloseWaitsForWriteAndClosesOnlyOnce() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let closed = expectation(description: "Native window closed")
        let delegate = fixture.makeCloseGuard(willClose: { closed.fulfill() })
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        XCTAssertFalse(delegate.windowShouldClose(fixture.window))
        XCTAssertFalse(delegate.windowShouldClose(fixture.window))
        XCTAssertFalse(fixture.didPrompt)

        fixture.unblock()
        await fulfillment(of: [closed], timeout: 10)

        XCTAssertTrue(fixture.didPrompt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.backingFile.path))
        XCTAssertNil(try fixture.store.loadRecoveryDraft())
    }

    func testQuitReplacesAWindowCloseStillWaitingForAutosave() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let delegate = fixture.makeCloseGuard(willClose: { XCTFail("Quit owns the final decision.") })
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        XCTAssertFalse(delegate.windowShouldClose(fixture.window))
        let decided = expectation(description: "Deferred quit succeeded")
        XCTAssertEqual(WindowCloseGuardDelegate.requestApplicationClose([fixture.window]) { allowed in
            XCTAssertTrue(allowed)
            decided.fulfill()
        }, .terminateLater)

        fixture.unblock()
        await fulfillment(of: [decided], timeout: 10)
        withExtendedLifetime(delegate) {}

        XCTAssertTrue(fixture.didPrompt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.backingFile.path))
    }

    func testQuitCanReplyWhileAppKitRunsOnlyTheModalMode() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        let delegate = fixture.makeCloseGuard()
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        let loop = CFRunLoopGetMain()
        let mode = CFRunLoopMode(rawValue: RunLoop.Mode.modalPanel.rawValue as CFString)
        var decision: Bool?
        XCTAssertEqual(WindowCloseGuardDelegate.requestApplicationClose([fixture.window]) { allowed in
            XCTAssertEqual(RunLoop.current.currentMode, .modalPanel)
            decision = allowed
            CFRunLoopStop(loop)
        }, .terminateLater)

        // Release the writer as the isolated modal loop goes to sleep.
        // The reply has to wake it before the timeout timer can fire.
        let observer = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            false,
            0
        ) { _, _ in
            MainActor.assumeIsolated { fixture.unblock() }
        }
        CFRunLoopAddObserver(loop, observer, mode)
        let timeout = Timer(timeInterval: 2, repeats: false) { _ in }
        RunLoop.main.add(timeout, forMode: .modalPanel)
        defer {
            timeout.invalidate()
            CFRunLoopRemoveObserver(loop, observer, mode)
        }
        let result = withExtendedLifetime(delegate) { runModalMode(mode) }
        XCTAssertEqual(result, .stopped)
        XCTAssertTrue(timeout.isValid)

        XCTAssertEqual(decision, true)
        XCTAssertTrue(fixture.didPrompt)
    }

    func testTabCloseDoesNotWaitForAnotherWriteQueuedBehindItsOwn() async throws {
        let fixture = try PendingUntitledAutosave()
        let otherGate = DispatchSemaphore(value: 0)
        defer { fixture.unblock(); otherGate.signal(); fixture.removeTestDirectory() }
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        var other = MarkdownDocument.empty
        other.text = "Another tab"
        let otherSession = other.sessionID
        let otherApplied = expectation(description: "Other write applied")
        fixture.scheduler.requestAutoSave(other, allowsUntitledDocuments: true, write: { _ in
            _ = otherGate.wait(timeout: .now() + 5)
            return DocumentAutoSaveResult(document: nil, alert: nil)
        }, applyResult: { _, _ in otherApplied.fulfill() })
        XCTAssertTrue(fixture.scheduler.isWriting(sessionID: otherSession))

        let preparation = try XCTUnwrap(fixture.scheduler.prepareClose(.tab(fixture.document.sessionID)))
        XCTAssertTrue(preparation.hasWrites)
        let firstReady = expectation(description: "Target tab can close while the other tab is still writing")
        preparation.afterWrites {
            XCTAssertTrue(preparation.beginDecision())
            XCTAssertNotNil(fixture.document.fileURL)
            XCTAssertTrue(fixture.scheduler.isWriting(sessionID: otherSession))
            preparation.release()
            firstReady.fulfill()
        }

        fixture.unblock()
        await fulfillment(of: [firstReady], timeout: 10)
        otherGate.signal()
        await fulfillment(of: [otherApplied], timeout: 10)
    }

    func testClosingAnotherTabDoesNotWaitForUnrelatedWrites() async throws {
        let fixture = try PendingUntitledAutosave()
        defer { fixture.unblock(); fixture.removeTestDirectory() }
        fixture.start()
        await fulfillment(of: [fixture.writeStarted], timeout: 10)

        let preparation = try XCTUnwrap(fixture.scheduler.prepareClose(.tab(UUID())))
        XCTAssertFalse(preparation.hasWrites)
        XCTAssertNil(fixture.scheduler.prepareClose(.tab(fixture.document.sessionID)))

        preparation.release()
        fixture.unblock()
        await fulfillment(of: [fixture.writeApplied], timeout: 10)
    }

    private func runModalMode(_ mode: CFRunLoopMode) -> CFRunLoopRunResult {
        CFRunLoopRunInMode(mode, 2, false)
    }
}

@MainActor
private final class PendingUntitledAutosave {
    let window = NSWindow()
    let scheduler = AutoSaveScheduler(schedule: { $0() }, io: .serial())
    let writeStarted = XCTestExpectation(description: "Autosave has started")
    let writeApplied = XCTestExpectation(description: "Autosave result reached its tab")
    let store: CrashRecoveryStore
    let backingFile: URL
    private(set) var document: MarkdownDocument
    private(set) var didPrompt = false

    private let gate = DispatchSemaphore(value: 0)
    private let directory: URL

    init() throws {
        directory = try makeMarkdownTextViewTemporaryDirectory()
        backingFile = directory.appendingPathComponent("Untitled.md")
        store = CrashRecoveryStore(directory: directory.appendingPathComponent("Recovery"))
        document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Pending save",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
        window.isReleasedWhenClosed = false
        try store.storeRecoveryDraft(for: document)
    }

    func start(onApply: @escaping @MainActor () -> Void = {}) {
        scheduler.requestAutoSave(
            document,
            allowsUntitledDocuments: true,
            write: { [gate, writeStarted, backingFile] document in
                writeStarted.fulfill()
                guard gate.wait(timeout: .now() + 5) == .success else {
                    return DocumentAutoSaveResult(document: nil, alert: nil)
                }
                return DocumentAutoSaveController(
                    saveDocument: MarkdownFileService().save,
                    untitledAutosaveURL: { _ in backingFile }
                ).autoSave(document)
            },
            applyResult: { [self] _, result in
                if let savedDocument = result.document { document = savedDocument }
                writeApplied.fulfill()
                onApply()
            }
        )
    }

    func makeCloseGuard(
        decision: UnsavedChangesDecision = .discard,
        willClose: @escaping @MainActor () -> Void = {}
    ) -> WindowCloseGuardDelegate {
        let cleanup = DiscardedDocumentCleanupController(
            clearRecoveryDraft: store.clearRecoveryDraft(sessionID:),
            shouldRemoveAutosavedUntitledFile: { [backingFile] in $0 == backingFile }
        )
        let controller = DocumentCloseDecisionController(
            promptForUnsavedChanges: { [self] target in
                XCTAssertFalse(didPrompt)
                didPrompt = true
                XCTAssertNotNil(target.fileURL)
                XCTAssertTrue(FileManager.default.fileExists(atPath: backingFile.path))
                return decision
            },
            saveDocument: { _ in false },
            discardDocument: { cleanup.cleanupAfterDiscarding($0) == nil }
        )
        let delegate = WindowCloseGuardDelegate(willClose: willClose, autoSave: scheduler, planClose: { [self] in
            controller.closePlan(for: [document])
        })
        window.delegate = delegate
        return delegate
    }

    func unblock() { gate.signal() }

    func removeTestDirectory() {
        try? FileManager.default.removeItem(at: directory)
    }
}

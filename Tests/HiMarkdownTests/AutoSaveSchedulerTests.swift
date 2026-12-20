import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class AutoSaveSchedulerTests: XCTestCase {
    func testEachDocumentKeepsItsOwnPendingAutoSaveSlot() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "First.md", text: "# First\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Latest.md", text: "# Latest\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )

        XCTAssertTrue(recorder.saved.isEmpty)

        scheduled?()

        // Distinct documents keep distinct slots: switching tabs inside the
        // debounce no longer drops the first tab's pending autosave.
        XCTAssertEqual(recorder.saved.map(\.displayName), ["First.md", "Latest.md"])
        XCTAssertEqual(recorder.applied.map(\.displayName), ["First.md", "Latest.md"])
        XCTAssertFalse(try XCTUnwrap(recorder.applied.first).isDirty)
    }

    func testDoesNotScheduleAutoSaveForUnsavedDocument() {
        var didSchedule = false
        let scheduler = AutoSaveScheduler(schedule: { _ in
            didSchedule = true
        })
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        scheduler.requestAutoSave(
            document,
            write: { _ in
                XCTFail("Unsaved documents should not be auto-saved without a destination.")
                return DocumentAutoSaveResult(document: nil, alert: nil)
            },
            applyResult: { _, _ in
                XCTFail("Unsaved documents should not apply an auto-save result.")
            }
        )

        XCTAssertFalse(didSchedule)
    }

    func testDoesNotScheduleAutoSaveForCleanDocument() {
        var didSchedule = false
        let scheduler = AutoSaveScheduler(schedule: { _ in
            didSchedule = true
        })
        let document = MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: URL(fileURLWithPath: "/tmp/Clean.md"),
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )

        scheduler.requestAutoSave(
            document,
            write: { _ in
                XCTFail("Clean documents should not be auto-saved.")
                return DocumentAutoSaveResult(document: nil, alert: nil)
            },
            applyResult: { _, _ in
                XCTFail("Clean documents should not apply an auto-save result.")
            }
        )

        XCTAssertFalse(didSchedule)
    }

    func testCleanDocumentClearsPendingAutoSaveForSameFile() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })
        let fileURL = URL(fileURLWithPath: "/tmp/Draft.md")

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Draft.md", text: "# Dirty\n", fileURL: fileURL),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduler.requestAutoSave(
            cleanDocument(displayName: "Draft.md", text: "# Dirty\n", fileURL: fileURL),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )

        scheduled?()

        XCTAssertTrue(recorder.saved.isEmpty)
    }

    func testCleanDifferentDocumentKeepsThePreviousTabsPendingAutoSave() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })

        scheduler.requestAutoSave(
            dirtyDocument(
                displayName: "Discarded.md",
                text: "# Discarded edits\n",
                fileURL: URL(fileURLWithPath: "/tmp/Discarded.md")
            ),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduler.requestAutoSave(
            cleanDocument(
                displayName: "Current.md",
                text: "# Current\n",
                fileURL: URL(fileURLWithPath: "/tmp/Current.md")
            ),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )

        scheduled?()

        // Tab B activating clean must not drop tab A's pending edits — the
        // single-slot model silently lost them.
        XCTAssertEqual(recorder.saved.map(\.displayName), ["Discarded.md"])
    }

    func testUnsavedCurrentDocumentKeepsThePreviousTabsPendingAutoSave() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })

        scheduler.requestAutoSave(
            dirtyDocument(
                displayName: "Discarded.md",
                text: "# Discarded edits\n",
                fileURL: URL(fileURLWithPath: "/tmp/Discarded.md")
            ),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduler.requestAutoSave(
            MarkdownDocument(
                displayName: "Untitled.md",
                text: "# Unsaved current\n",
                fileURL: nil,
                savedText: "",
                loadedFileModificationDate: nil
            ),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )

        scheduled?()

        // An untitled tab (autosave disallowed) clears only its own slot.
        XCTAssertEqual(recorder.saved.map(\.displayName), ["Discarded.md"])
    }

    func testAllowsNewAutoSaveAfterScheduledSaveRuns() {
        var scheduledActions: [() -> Void] = []
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduledActions.append(action)
        })

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "First.md", text: "# First\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduledActions.removeFirst()()

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Second.md", text: "# Second\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduledActions.removeFirst()()

        XCTAssertEqual(recorder.saved.map(\.displayName), ["First.md", "Second.md"])
    }

    func testScheduledActionDoesNotSaveAgainAfterFlush() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Draft.md", text: "# Draft\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )

        scheduler.flushPendingAutoSave()
        scheduled?()

        XCTAssertEqual(recorder.saved.map(\.displayName), ["Draft.md"])
    }

    func testAllowsNewAutoSaveAfterFailedSave() {
        var scheduledActions: [() -> Void] = []
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduledActions.append(action)
        })

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "First.md", text: "# First\n"),
            write: { _ in DocumentAutoSaveResult(document: nil, alert: nil) },
            applyResult: { _, result in
                if result.document != nil {
                    XCTFail("Failed auto-save should not apply a saved document.")
                }
            }
        )
        scheduledActions.removeFirst()()

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Second.md", text: "# Second\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )
        scheduledActions.removeFirst()()

        XCTAssertEqual(recorder.saved.map(\.displayName), ["Second.md"])
    }

    func testScheduledFailedSaveStillRunsWriteSideEffects() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Conflict.md", text: "# Local edits\n"),
            write: { document in
                recorder.recordMessage("\(document.displayName) changed on disk")
                return DocumentAutoSaveResult(document: nil, alert: nil)
            },
            applyResult: recorder.recordingApply
        )

        scheduled?()

        XCTAssertEqual(recorder.messages, ["Conflict.md changed on disk"])
        XCTAssertTrue(recorder.applied.isEmpty)
    }

    func testScheduledExternalConflictAutosaveReturnsWarningToTheOriginatingTab() {
        var scheduled: (() -> Void)?
        let scheduler = AutoSaveScheduler(schedule: { action in
            scheduled = action
        })
        let document = dirtyDocument(displayName: "Conflict.md", text: "# Local edits\n")
        let applied = expectation(description: "Conflict returned")

        scheduler.requestAutoSave(
            document,
            write: { original in
                let controller = DocumentAutoSaveController { _, _ in
                    throw MarkdownFileService.FileError.externalModificationDetected
                }
                return controller.autoSave(original)
            },
            applyResult: { original, result in
                XCTAssertEqual(original.sessionID, document.sessionID)
                XCTAssertEqual(result.externalChange?.url, document.fileURL)
                XCTAssertEqual(result.externalChange?.fingerprint.exists, true)
                XCTAssertNil(result.alert)
                XCTAssertNil(result.document)
                applied.fulfill()
            }
        )

        scheduled?()
        wait(for: [applied], timeout: 1)
    }

    func testFlushedFailedSaveStillRunsWriteSideEffects() {
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { _ in })

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Conflict.md", text: "# Local edits\n"),
            write: { document in
                recorder.recordMessage("\(document.displayName) changed on disk")
                return DocumentAutoSaveResult(document: nil, alert: nil)
            },
            applyResult: recorder.recordingApply
        )

        scheduler.flushPendingAutoSave()

        XCTAssertEqual(recorder.messages, ["Conflict.md changed on disk"])
        XCTAssertTrue(recorder.applied.isEmpty)
    }

    // MARK: - Backgrounding-safety guarantee

    /// The property that matters most: a flush initiated right before the app is
    /// suspended/backgrounded must have written the bytes to disk BEFORE it
    /// returns. Drive the real serial IO queue with a slow write and assert the
    /// write has landed by the time `flushPendingAutoSave()` returns. Regressing
    /// the flush to fire-and-forget (dropping `AutoSaveIO.barrier()`) fails this:
    /// the sleeping write would still be running on the queue when the assertion
    /// fires.
    func testFlushBlocksUntilBackgroundWriteLandsBeforeReturning() {
        let writeLanded = AtomicFlag()
        let scheduler = AutoSaveScheduler(schedule: { _ in }, io: .serial())

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Draft.md", text: "# Draft\n"),
            write: { document in
                Thread.sleep(forTimeInterval: 0.2)
                writeLanded.set()
                return DocumentAutoSaveResult(document: savedDocument(from: document), alert: nil)
            },
            applyResult: { _, _ in }
        )

        XCTAssertFalse(writeLanded.isSet, "Nothing should have written before the flush ran.")
        scheduler.flushPendingAutoSave()
        XCTAssertTrue(
            writeLanded.isSet,
            "flushPendingAutoSave() must not return until the pending write has landed on disk."
        )
    }

    /// A flush also drains an already-in-flight DEBOUNCED write (the two paths
    /// share one serial queue), so the durability guarantee holds even when the
    /// debounce fired moments before the app started backgrounding.
    func testFlushDrainsAnAlreadyInFlightDebouncedWrite() {
        let writeLanded = AtomicFlag()
        var scheduledAction: (() -> Void)?
        let scheduler = AutoSaveScheduler(schedule: { scheduledAction = $0 }, io: .serial())

        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Draft.md", text: "# Draft\n"),
            write: { document in
                Thread.sleep(forTimeInterval: 0.2)
                writeLanded.set()
                return DocumentAutoSaveResult(document: savedDocument(from: document), alert: nil)
            },
            applyResult: { _, _ in }
        )

        // Fire the debounce: the write is now running on the serial IO queue.
        scheduledAction?()
        // A flush right behind it must wait for that in-flight write to finish.
        scheduler.flushPendingAutoSave()
        XCTAssertTrue(
            writeLanded.isSet,
            "flushPendingAutoSave() must drain the in-flight debounced write before returning."
        )
    }

    /// The debounced write runs OFF the main thread (so typing does not stall on
    /// `Data.write`), and its follow-up runs ON the main thread (so it may touch
    /// the SwiftUI view state).
    func testDebouncedAutoSaveRunsWriteOffMainAndAppliesOnMain() {
        let applied = expectation(description: "apply runs on the main thread")
        var scheduledAction: (() -> Void)?
        let scheduler = AutoSaveScheduler(schedule: { scheduledAction = $0 }, io: .serial())

        let draft = dirtyDocument(displayName: "Draft.md", text: "# Draft\n")
        scheduler.requestAutoSave(
            draft,
            write: { document in
                XCTAssertFalse(Thread.isMainThread, "The autosave write must run off the main thread.")
                return DocumentAutoSaveResult(document: savedDocument(from: document), alert: nil)
            },
            applyResult: { _, result in
                XCTAssertTrue(Thread.isMainThread, "The autosave follow-up must run on the main thread.")
                XCTAssertNotNil(result.document)
                applied.fulfill()
            }
        )

        scheduledAction?()
        XCTAssertTrue(scheduler.isWriting(sessionID: draft.sessionID))
        wait(for: [applied], timeout: 2)
        XCTAssertFalse(scheduler.isWriting(sessionID: draft.sessionID))
    }

    // MARK: - Manual file commands

    func testManualSaveUsesTheAppliedAutosaveBaselineAndLatestEdits() async throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        let url = directory.appendingPathComponent("Note.md")
        let finishWrite = DispatchSemaphore(value: 0)
        defer {
            finishWrite.signal()
            try? FileManager.default.removeItem(at: directory)
        }
        let fileService = MarkdownFileService()
        try "Original".write(to: url, atomically: true, encoding: .utf8)
        var workspace = MarkdownDocumentWorkspace(initial: try fileService.load(url))
        let session = workspace.activeDocumentID
        workspace.activeDocument.text = "First edit"
        let bytesWritten = expectation(description: "Autosave has written the first edit")
        let manualSaveFinished = expectation(description: "Manual save has written the latest edit")
        let scheduler = AutoSaveScheduler(schedule: { $0() }, io: .serial())
        scheduler.requestAutoSave(workspace.activeDocument, write: { document in
            let result = DocumentAutoSaveController(saveDocument: MarkdownFileService().save).autoSave(document)
            XCTAssertNotNil(result.document)
            bytesWritten.fulfill()
            _ = finishWrite.wait(timeout: .now() + 5)
            return result
        }, applyResult: { _, result in
            guard let saved = result.document else { return }
            XCTAssertEqual(workspace.applyAutoSaved(saved, accept: { _ in false }), .advancedBaseline)
        })
        await fulfillment(of: [bytesWritten], timeout: 2)

        workspace.activeDocument.text = "Latest edit"
        XCTAssertTrue(try fileService.hasExternalChanges(for: workspace.activeDocument))
        scheduler.afterAutosaves(for: [session]) {
            var current = workspace.activeDocument
            XCTAssertEqual(current.savedText, "First edit")
            XCTAssertEqual(current.text, "Latest edit")
            let result = DocumentSaveController(saveDocument: fileService.save).save(&current, to: url)
            XCTAssertTrue(result.didSave)
            XCTAssertNil(result.externalChange)
            scheduler.cancelPendingAutoSave(for: current)
            manualSaveFinished.fulfill()
        }
        scheduler.requestAutoSave(workspace.activeDocument, write: { _ in
            XCTFail("A new autosave must stay queued while the manual save waits.")
            return DocumentAutoSaveResult(document: nil, alert: nil)
        }, applyResult: { _, _ in })
        scheduler.flushPendingAutoSave()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "First edit")

        finishWrite.signal()
        await fulfillment(of: [manualSaveFinished], timeout: 2)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Latest edit")
    }

    func testManualCommandsWaitOnlyForWritesInTheirOwnScope() async {
        let holdingWrite = DispatchSemaphore(value: 0)
        defer { holdingWrite.signal() }
        let document = dirtyDocument(displayName: "Writing.md", text: "Writing")
        let other = dirtyDocument(displayName: "Other.md", text: "Other")
        let scheduler = AutoSaveScheduler(schedule: { $0() }, io: .serial())
        let recorder = AutoSaveRecorder()
        scheduler.requestAutoSave(document, write: { draft in
            _ = holdingWrite.wait(timeout: .now() + 5)
            return recorder.recordingWrite(draft)
        }, applyResult: recorder.recordingApply)

        var didSaveOther = false
        scheduler.afterAutosaves(for: [other.sessionID]) { didSaveOther = true }
        XCTAssertTrue(didSaveOther)
        scheduler.afterAutosaves(for: [document.sessionID]) {}
        scheduler.requestAutoSave(other, write: recorder.recordingWrite, applyResult: recorder.recordingApply)
        XCTAssertTrue(
            scheduler.isWriting(sessionID: other.sessionID),
            "A waiting manual Save must not hold a different tab's autosave."
        )
        let allSaved = expectation(description: "Save All waited for its writing document")
        scheduler.afterAutosaves(for: [document.sessionID, other.sessionID]) {
            XCTAssertEqual(recorder.applied.count, 2)
            allSaved.fulfill()
        }
        XCTAssertTrue(recorder.applied.isEmpty)

        holdingWrite.signal()
        await fulfillment(of: [allSaved], timeout: 2)
    }

    // MARK: - Discard and the unsaved-changes prompt

    func testCancelPendingDropsOnlyThatDocumentsSlot() {
        var scheduled: (() -> Void)?
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in scheduled = action })
        let discarded = dirtyDocument(displayName: "Discarded.md", text: "# Discarded\n")
        let kept = dirtyDocument(displayName: "Kept.md", text: "# Kept\n")
        scheduler.requestAutoSave(discarded, write: recorder.recordingWrite, applyResult: recorder.recordingApply)
        scheduler.requestAutoSave(kept, write: recorder.recordingWrite, applyResult: recorder.recordingApply)

        scheduler.cancelPendingAutoSave(for: discarded)
        scheduled?()

        XCTAssertEqual(recorder.saved.map(\.displayName), ["Kept.md"], "a discarded document must never be written")
    }

    func testSuspendedSchedulerHoldsPendingWritesUntilResumed() {
        var scheduled: [() -> Void] = []
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in scheduled.append(action) })
        scheduler.requestAutoSave(
            dirtyDocument(displayName: "Held.md", text: "# Held\n"),
            write: recorder.recordingWrite,
            applyResult: recorder.recordingApply
        )

        scheduler.suspend()
        scheduler.flushPendingAutoSave()
        scheduled.removeFirst()()

        XCTAssertTrue(recorder.saved.isEmpty, "no write may land while the unsaved-changes prompt is open")

        scheduler.resume()
        XCTAssertEqual(scheduled.count, 1, "resuming reschedules the held write")
        scheduled.removeFirst()()

        XCTAssertEqual(recorder.saved.map(\.displayName), ["Held.md"])
    }

    func testSceneFlushDoesNotWriteWhileCloseChoiceIsPending() {
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { _ in })
        let document = dirtyDocument(displayName: "Held.md", text: "# Held\n")
        scheduler.requestAutoSave(document, write: recorder.recordingWrite, applyResult: recorder.recordingApply)

        scheduler.suspend()
        scheduler.flushPendingAutoSave()
        XCTAssertTrue(recorder.saved.isEmpty)

        scheduler.resume()
        scheduler.flushPendingAutoSave()
        XCTAssertEqual(recorder.saved.map(\.sessionID), [document.sessionID])
    }

    func testCancelDuringSuspensionNeverWrites() {
        var scheduled: [() -> Void] = []
        let recorder = AutoSaveRecorder()
        let scheduler = AutoSaveScheduler(schedule: { action in scheduled.append(action) })
        let document = dirtyDocument(displayName: "Gone.md", text: "# Gone\n")
        scheduler.requestAutoSave(document, write: recorder.recordingWrite, applyResult: recorder.recordingApply)

        scheduler.suspend()
        scheduled.removeFirst()()
        scheduler.cancelPendingAutoSave(for: document)
        scheduler.resume()

        XCTAssertTrue(scheduled.isEmpty, "nothing is left to reschedule after the cancel")
        XCTAssertTrue(recorder.saved.isEmpty)
    }

    private func dirtyDocument(displayName: String, text: String) -> MarkdownDocument {
        dirtyDocument(
            displayName: displayName,
            text: text,
            fileURL: URL(fileURLWithPath: "/tmp/\(displayName)")
        )
    }

    private func dirtyDocument(displayName: String, text: String, fileURL: URL) -> MarkdownDocument {
        MarkdownDocument(
            displayName: displayName,
            text: text,
            fileURL: fileURL,
            savedText: "# Previous\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 0)
        )
    }

    private func cleanDocument(displayName: String, text: String, fileURL: URL) -> MarkdownDocument {
        MarkdownDocument(
            displayName: displayName,
            text: text,
            fileURL: fileURL,
            savedText: text,
            loadedFileModificationDate: Date(timeIntervalSince1970: 1)
        )
    }
}

/// Records what each autosave wrote and applied. `@unchecked Sendable` because
/// the `write` half runs on the scheduler's serial IO queue while the tests read
/// back on the main actor: an `NSLock` serializes both.
private final class AutoSaveRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var savedDocuments: [MarkdownDocument] = []
    private var appliedDocuments: [MarkdownDocument] = []
    private var alertPresentations: [AppAlertPresentation] = []
    private var sideEffectMessages: [String] = []

    var recordingWrite: AutoSaveScheduler.Write {
        { [self] document in
            recordSaved(document)
            return DocumentAutoSaveResult(document: savedDocument(from: document), alert: nil)
        }
    }

    var recordingApply: AutoSaveScheduler.ApplyResult {
        { [self] _, result in
            if let document = result.document {
                recordApplied(document)
            }
            if let alert = result.alert {
                recordAlert(alert)
            }
        }
    }

    func recordSaved(_ document: MarkdownDocument) { lock.withLock { savedDocuments.append(document) } }
    func recordApplied(_ document: MarkdownDocument) { lock.withLock { appliedDocuments.append(document) } }
    func recordAlert(_ alert: AppAlertPresentation) { lock.withLock { alertPresentations.append(alert) } }
    func recordMessage(_ message: String) { lock.withLock { sideEffectMessages.append(message) } }

    var saved: [MarkdownDocument] { lock.withLock { savedDocuments } }
    var applied: [MarkdownDocument] { lock.withLock { appliedDocuments } }
    var alerts: [AppAlertPresentation] { lock.withLock { alertPresentations } }
    var messages: [String] { lock.withLock { sideEffectMessages } }
}

/// A thread-safe one-shot flag, for asserting whether a background write has run.
private final class AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func set() { lock.withLock { flag = true } }
    var isSet: Bool { lock.withLock { flag } }
}

private func savedDocument(from document: MarkdownDocument) -> MarkdownDocument {
    MarkdownDocument(
        displayName: document.displayName,
        text: document.text,
        fileURL: document.fileURL,
        savedText: document.text,
        loadedFileModificationDate: Date(timeIntervalSince1970: 1),
        lineEnding: document.lineEnding,
        textEncoding: document.textEncoding
    )
}

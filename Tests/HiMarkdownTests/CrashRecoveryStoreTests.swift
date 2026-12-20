import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class CrashRecoveryStoreTests: XCTestCase {
    func testStoresDirtyDocumentForRecovery() throws {
        let directory = try makeTemporaryDirectory()
        let createdAt = Date(timeIntervalSince1970: 123)
        let store = CrashRecoveryStore(directory: directory, now: { createdAt })
        let fileURL = URL(fileURLWithPath: "/Users/example/Documents/Note.md")
        let document = MarkdownDocument(
            displayName: "Note.md",
            text: "# Local edits\n",
            fileURL: fileURL,
            savedText: "# Saved\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 100),
            lineEnding: .lf,
            textEncoding: .utf8
        )

        try store.storeRecoveryDraft(for: document)
        let draft = try XCTUnwrap(store.loadRecoveryDraft())

        XCTAssertEqual(draft.sessionID, document.sessionID)
        XCTAssertEqual(draft.displayName, "Note.md")
        XCTAssertEqual(draft.text, "# Local edits\n")
        XCTAssertEqual(draft.fileURL, fileURL)
        // The persisted payload stores only whether the document was dirty
        // (`document.text != document.savedText`), not the saved text itself
        // — restoring reconstructs a document that is dirty, not one whose
        // `savedText` matches the original saved bytes.
        XCTAssertTrue(draft.restoredDocument().isDirty)
        XCTAssertEqual(draft.lineEnding, .lf)
        XCTAssertEqual(draft.textEncoding, .utf8)
        XCTAssertEqual(draft.createdAt, createdAt)
    }

    /// The persisted payload stores an `isDirty` bool computed at persist
    /// time instead of the full `savedText` string (`RecoveryPayload` no
    /// longer round-trips the saved text itself — see its `isDirty` doc
    /// comment). This pins that the restored document's dirtiness still
    /// reconstructs correctly across a real store → disk → load →
    /// `restoredDocument()` round trip, for both a dirty document and a
    /// clean-but-recoverable (autosaved-untitled) one.
    func testIsDirtyReconstructsAcrossStoreAndLoadRoundTrip() throws {
        let directory = try makeTemporaryDirectory()
        let store = CrashRecoveryStore(directory: directory)

        let dirtyDocument = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Local edits\n",
            fileURL: URL(fileURLWithPath: "/Users/example/Documents/Dirty.md"),
            savedText: "# Saved\n",
            loadedFileModificationDate: nil,
            lineEnding: .lf,
            textEncoding: .utf8
        )
        let cleanAutosavedUntitledDocument = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected\n",
            fileURL: URL(
                fileURLWithPath: "/Users/example/Library/Application Support/Hi Markdown/Autosaved Untitled/Untitled.md"
            ),
            savedText: "# Protected\n",
            loadedFileModificationDate: nil,
            lineEnding: .lf,
            textEncoding: .utf8,
            isAutosavedUntitled: true
        )
        XCTAssertTrue(dirtyDocument.isDirty)
        XCTAssertFalse(cleanAutosavedUntitledDocument.isDirty)

        try store.storeRecoveryDraft(for: dirtyDocument)
        try store.storeRecoveryDraft(for: cleanAutosavedUntitledDocument)
        let drafts = try store.loadAllRecoveryDrafts()

        let restoredDirty = try XCTUnwrap(drafts.first { $0.sessionID == dirtyDocument.sessionID }).restoredDocument()
        XCTAssertTrue(restoredDirty.isDirty, "a dirty document reopens dirty after recovery")

        let restoredClean = try XCTUnwrap(drafts.first { $0.sessionID == cleanAutosavedUntitledDocument.sessionID })
            .restoredDocument()
        // Autosaved-untitled documents always reopen dirty regardless of the
        // persisted isDirty bit — restoredDocument() forces savedText to ""
        // for that case, since there is no on-disk user file to consider the
        // recovered content already "saved" against.
        XCTAssertTrue(restoredClean.isDirty, "an autosaved-untitled document always reopens dirty")
    }

    func testCorruptDraftDoesNotBlockRecoveringValidDrafts() throws {
        let directory = try makeTemporaryDirectory()
        let store = CrashRecoveryStore(directory: directory)
        let document = MarkdownDocument(
            displayName: "Good.md",
            text: "# Recoverable\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
        try store.storeRecoveryDraft(for: document)

        // A sibling draft file that won't decode must be skipped, not abort the
        // whole recovery scan and lose every other crashed document.
        let corrupt = directory.appendingPathComponent("RecoveryDraft-\(UUID().uuidString).json")
        try Data("not json".utf8).write(to: corrupt)

        let drafts = try store.loadAllRecoveryDrafts()
        XCTAssertEqual(
            drafts.map(\.text),
            ["# Recoverable\n"],
            "the valid draft is still recovered despite a corrupt sibling"
        )
    }

    func testRemovesRecoveryDraftForCleanDocument() throws {
        let directory = try makeTemporaryDirectory()
        let store = CrashRecoveryStore(directory: directory)
        let sessionID = UUID()
        let dirtyDocument = MarkdownDocument(
            sessionID: sessionID,
            displayName: "Draft.md",
            text: "# Dirty\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
        let cleanDocument = MarkdownDocument(
            sessionID: sessionID,
            displayName: "Draft.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )

        try store.storeRecoveryDraft(for: dirtyDocument)
        XCTAssertNotNil(try store.loadRecoveryDraft())

        try store.storeRecoveryDraft(for: cleanDocument)

        XCTAssertNil(try store.loadRecoveryDraft())
    }

    func testStoresMultipleDirtyDocumentsAsIndependentDrafts() throws {
        let directory = try makeTemporaryDirectory()
        let store = CrashRecoveryStore(directory: directory, now: { Date(timeIntervalSince1970: 10) })
        let first = MarkdownDocument(
            displayName: "First.md",
            text: "# First\nDirty\n",
            fileURL: nil,
            savedText: "# First\n",
            loadedFileModificationDate: nil
        )
        let second = MarkdownDocument(
            displayName: "Second.md",
            text: "# Second\nDirty\n",
            fileURL: nil,
            savedText: "# Second\n",
            loadedFileModificationDate: nil
        )

        try store.storeRecoveryDraft(for: first)
        try store.storeRecoveryDraft(for: second)

        let drafts = try store.loadAllRecoveryDrafts()
        XCTAssertEqual(Set(drafts.map(\.sessionID)), Set([first.sessionID, second.sessionID]))
        XCTAssertEqual(Set(drafts.map(\.displayName)), Set(["First.md", "Second.md"]))
    }

    func testCleanDocumentClearsOnlyItsOwnRecoveryDraft() throws {
        let directory = try makeTemporaryDirectory()
        let store = CrashRecoveryStore(directory: directory)
        let first = MarkdownDocument(
            displayName: "First.md",
            text: "# First\nDirty\n",
            fileURL: nil,
            savedText: "# First\n",
            loadedFileModificationDate: nil
        )
        let second = MarkdownDocument(
            displayName: "Second.md",
            text: "# Second\nDirty\n",
            fileURL: nil,
            savedText: "# Second\n",
            loadedFileModificationDate: nil
        )
        let cleanFirst = MarkdownDocument(
            sessionID: first.sessionID,
            displayName: "First.md",
            text: "# First\n",
            fileURL: nil,
            savedText: "# First\n",
            loadedFileModificationDate: nil
        )

        try store.storeRecoveryDraft(for: first)
        try store.storeRecoveryDraft(for: second)
        try store.storeRecoveryDraft(for: cleanFirst)

        let drafts = try store.loadAllRecoveryDrafts()
        XCTAssertEqual(drafts.map(\.sessionID), [second.sessionID])
    }

    func testStoresCleanAutosavedUntitledDocumentForRecovery() throws {
        let directory = try makeTemporaryDirectory()
        let createdAt = Date(timeIntervalSince1970: 789)
        let store = CrashRecoveryStore(directory: directory, now: { createdAt })
        let autosaveURL =
            URL(
                fileURLWithPath: "/Users/example/Library/Application Support/Hi Markdown/Autosaved Untitled/Untitled.md"
            )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: autosaveURL,
            savedText: "# Protected draft\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 700),
            lineEnding: .lf,
            textEncoding: .utf8,
            isAutosavedUntitled: true
        )

        try store.storeRecoveryDraft(for: document)
        let draft = try XCTUnwrap(store.loadRecoveryDraft())

        XCTAssertEqual(draft.displayName, "Untitled.md")
        XCTAssertEqual(draft.text, "# Protected draft\n")
        XCTAssertEqual(draft.fileURL, autosaveURL)
        // The document was clean (text == savedText), so the persisted
        // isDirty bool reconstructs savedText as exactly `text` — equal to
        // the original saved bytes here only because the source document was
        // clean, not because the real saved text round-trips in general.
        XCTAssertEqual(draft.savedText, "# Protected draft\n")
        XCTAssertTrue(draft.isAutosavedUntitled)
        XCTAssertEqual(draft.createdAt, createdAt)
    }

    func testClearsRecoveryDraft() throws {
        let directory = try makeTemporaryDirectory()
        let store = CrashRecoveryStore(directory: directory)
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Dirty\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        try store.storeRecoveryDraft(for: document)
        try store.clearRecoveryDraft()

        XCTAssertNil(try store.loadRecoveryDraft())
    }

    func testCorruptRecoveryDraftIsQuarantinedAfterFailedLoad() throws {
        let directory = try makeTemporaryDirectory()
        let recoveryURL = directory.appendingPathComponent("RecoveryDraft-\(UUID().uuidString).json")
        let corruptData = Data("{ not valid recovery json".utf8)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try corruptData.write(to: recoveryURL)
        let store = CrashRecoveryStore(
            directory: directory,
            now: { Date(timeIntervalSince1970: 1234) }
        )

        XCTAssertNoThrow(try store.loadAllRecoveryDrafts())

        XCTAssertFalse(FileManager.default.fileExists(atPath: recoveryURL.path))
        let quarantinedURL = directory
            .appendingPathComponent("\(recoveryURL.deletingPathExtension().lastPathComponent).invalid-1234.json")
        XCTAssertEqual(try Data(contentsOf: quarantinedURL), corruptData)
        XCTAssertNil(try store.loadRecoveryDraft())
    }

    func testCorruptRecoveryDraftQuarantineAvoidsOverwritingEarlierInvalidDraft() throws {
        let directory = try makeTemporaryDirectory()
        let recoveryURL = directory.appendingPathComponent("RecoveryDraft-\(UUID().uuidString).json")
        let firstQuarantineURL = directory
            .appendingPathComponent("\(recoveryURL.deletingPathExtension().lastPathComponent).invalid-1234.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("older corrupt draft".utf8).write(to: firstQuarantineURL)
        try Data("new corrupt draft".utf8).write(to: recoveryURL)
        let store = CrashRecoveryStore(
            directory: directory,
            now: { Date(timeIntervalSince1970: 1234) }
        )

        XCTAssertNoThrow(try store.loadAllRecoveryDrafts())

        XCTAssertEqual(try String(contentsOf: firstQuarantineURL, encoding: .utf8), "older corrupt draft")
        let secondQuarantineURL = directory
            .appendingPathComponent("\(recoveryURL.deletingPathExtension().lastPathComponent).invalid-1234-2.json")
        XCTAssertEqual(try String(contentsOf: secondQuarantineURL, encoding: .utf8), "new corrupt draft")
    }

    func testRecoveredDraftRestoresDirtyMarkdownDocument() {
        let fileURL = URL(fileURLWithPath: "/Users/example/Documents/Note.md")
        let draft = RecoveredMarkdownDraft(
            displayName: "Note.md",
            text: "# Unsaved recovery\n",
            fileURL: fileURL,
            savedText: "# Last saved\n",
            lineEnding: .crlf,
            textEncoding: .utf8BOM,
            createdAt: Date(timeIntervalSince1970: 456)
        )

        let document = draft.restoredDocument()

        XCTAssertEqual(document.sessionID, draft.sessionID)
        XCTAssertEqual(document.displayName, "Recovered Note.md")
        XCTAssertEqual(document.text, "# Unsaved recovery\n")
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.savedText, "# Last saved\n")
        XCTAssertNil(document.loadedFileModificationDate)
        XCTAssertEqual(document.lineEnding, .crlf)
        XCTAssertEqual(document.textEncoding, .utf8BOM)
        XCTAssertTrue(document.isDirty)
    }

    func testRecoveredAutosavedUntitledDraftRestoresAsUnsavedUserDocument() {
        let draft = RecoveredMarkdownDraft(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(
                fileURLWithPath: "/Users/example/Library/Application Support/Hi Markdown/Autosaved Untitled/Untitled.md"
            ),
            savedText: "# Protected draft\n",
            lineEnding: .lf,
            textEncoding: .utf8,
            isAutosavedUntitled: true,
            createdAt: Date(timeIntervalSince1970: 790)
        )

        let document = draft.restoredDocument()

        XCTAssertEqual(document.displayName, "Recovered Untitled.md")
        XCTAssertEqual(document.text, "# Protected draft\n")
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.savedText, "")
        XCTAssertFalse(document.isAutosavedUntitled)
        XCTAssertTrue(document.isDirty)
    }

    /// A recovered document keeps its session ID, so a still-dirty recovered
    /// draft is re-stored under its already-prefixed name. Re-recovering it must
    /// not stack another `Recovered ` prefix, and an already-stacked draft on
    /// disk must self-heal to a single prefix.
    func testRecoveredPrefixDoesNotStackAcrossRepeatedRecoveries() {
        func restoredName(from displayName: String) -> String {
            RecoveredMarkdownDraft(
                displayName: displayName,
                text: "x",
                fileURL: nil,
                savedText: "",
                lineEnding: .lf,
                textEncoding: .utf8,
                isAutosavedUntitled: true,
                createdAt: Date(timeIntervalSince1970: 1)
            ).restoredDocument().displayName
        }

        XCTAssertEqual(restoredName(from: "Untitled.md"), "Recovered Untitled.md")
        XCTAssertEqual(restoredName(from: "Recovered Untitled.md"), "Recovered Untitled.md")
        XCTAssertEqual(restoredName(from: "Recovered Recovered Recovered Untitled.md"), "Recovered Untitled.md")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownCrashRecoveryTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

/// Background draft writes are totally ordered with clears through the
/// store's serial IO queue: a clear issued AFTER a queued write removes
/// the written draft, never the reverse — the resurrection race that kept
/// draft IO synchronous on the main thread.
final class CrashRecoveryStoreOrderingTests: XCTestCase {
    private func makeStore() throws -> (CrashRecoveryStore, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("RecoveryOrdering-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (CrashRecoveryStore(directory: dir), dir)
    }

    private func dirtyDocument() -> MarkdownDocument {
        var document = MarkdownDocument.empty
        document.text = "edited"
        return document
    }

    func testClearAfterQueuedBackgroundWriteCannotResurrectTheDraft() throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let document = dirtyDocument()

        for _ in 0..<20 {
            store.storeRecoveryDraftInBackground(for: document) { _ in }
        }
        try store.clearRecoveryDraft(sessionID: document.sessionID)

        XCTAssertTrue(try store.loadAllRecoveryDrafts().isEmpty, "the clear lands after every queued write")
    }

    func testBackgroundWriteIsVisibleToASubsequentLoad() throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let document = dirtyDocument()

        store.storeRecoveryDraftInBackground(for: document) { _ in }
        let drafts = try store.loadAllRecoveryDrafts()

        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts.first?.text, "edited")
    }

    @MainActor
    func testBackgroundWriteFailureSurfacesOnTheMainActor() {
        let store = CrashRecoveryStore(
            directory: URL(fileURLWithPath: "/dev/null/impossible")
        )
        let surfaced = expectation(description: "error surfaced")
        store.storeRecoveryDraftInBackground(for: dirtyDocument()) { _ in
            surfaced.fulfill()
        }
        wait(for: [surfaced], timeout: 5.0)
    }
}

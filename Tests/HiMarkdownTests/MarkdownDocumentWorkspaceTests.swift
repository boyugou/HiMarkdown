import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDocumentWorkspaceTests: XCTestCase {
    private func sampleDocument(named name: String, url: URL? = nil, text: String = "body") -> MarkdownDocument {
        MarkdownDocument(
            displayName: name,
            text: text,
            fileURL: url,
            savedText: text,
            loadedFileModificationDate: nil
        )
    }

    func testStartsWithSingleEmptyDocument() {
        let workspace = MarkdownDocumentWorkspace()
        XCTAssertEqual(workspace.documents.count, 1)
        XCTAssertEqual(workspace.activeIndex, 0)
        XCTAssertTrue(workspace.isLoneEmptyDefault)
    }

    func testAddNewAppendsAndActivates() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addNew(sampleDocument(named: "A.md"))
        workspace.addNew(sampleDocument(named: "B.md"))
        XCTAssertEqual(workspace.documents.count, 3)
        XCTAssertEqual(workspace.activeIndex, 2)
        XCTAssertEqual(workspace.activeDocument.displayName, "B.md")
    }

    func testNewUntitledTabsRecoverBothDraftsAndSwitchIndependently() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CrashRecoveryStore(directory: directory)
        var workspace = MarkdownDocumentWorkspace()
        workspace.activeDocument.text = "First draft"
        let first = workspace.activeDocument
        workspace.addNew()
        workspace.activeDocument.text = "Second draft"
        let second = workspace.activeDocument

        try store.storeRecoveryDraft(for: first)
        try store.storeRecoveryDraft(for: second)
        XCTAssertEqual(Set(try store.loadAllRecoveryDrafts().map(\.text)), ["First draft", "Second draft"])
        workspace.setActive(id: first.sessionID)
        XCTAssertEqual(workspace.activeDocument.text, "First draft")
        workspace.setActive(id: second.sessionID)
        XCTAssertEqual(workspace.activeDocument.text, "Second draft")
    }

    func testClosingTheLastTabAndOpeningAnotherWindowCreateFreshSessions() {
        var workspace = MarkdownDocumentWorkspace()
        let original = workspace.activeDocumentID
        workspace.close(at: 0)
        let secondWindow = MarkdownDocumentWorkspace()
        XCTAssertEqual(Set([original, workspace.activeDocumentID, secondWindow.activeDocumentID]).count, 3)
    }

    func testAddOrActivateReplacesLoneEmptyDefault() {
        var workspace = MarkdownDocumentWorkspace()
        let url = URL(fileURLWithPath: "/tmp/a.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: url))
        XCTAssertEqual(workspace.documents.count, 1)
        XCTAssertEqual(workspace.activeDocument.fileURL, url)
    }

    func testLateOpenAffectsOnlyTheNewTabWhenTheUserHasNavigatedElsewhere() {
        let active = sampleDocument(named: "Active.md", text: "In progress")
        let opened = sampleDocument(named: "Slow.md", url: URL(fileURLWithPath: "/tmp/Slow.md"))
        var workspace = MarkdownDocumentWorkspace(initial: active)
        let startingState = workspace

        XCTAssertTrue(workspace.applyDocumentOpen(opened, startedFrom: startingState, activate: false))
        XCTAssertEqual(workspace.activeDocument, active)
        XCTAssertEqual(workspace.documents, [active, opened])
    }

    func testLateReopenDoesNotOverwriteATabSavedDuringTheRead() {
        let url = URL(fileURLWithPath: "/tmp/Open.md")
        let original = sampleDocument(named: "Open.md", url: url, text: "old")
        var workspace = MarkdownDocumentWorkspace(initial: original)
        let startingState = workspace
        workspace.activeDocument.text = "edited and saved"
        workspace.activeDocument.savedText = "edited and saved"

        XCTAssertTrue(workspace.applyDocumentOpen(original, startedFrom: startingState, activate: true))
        XCTAssertEqual(workspace.activeDocument.text, "edited and saved")
        XCTAssertEqual(workspace.documents.count, 1)
    }

    func testLateReopenDoesNotResurrectAClosedTab() {
        let url = URL(fileURLWithPath: "/tmp/Open.md")
        let original = sampleDocument(named: "Open.md", url: url)
        var workspace = MarkdownDocumentWorkspace(initial: original)
        let startingState = workspace
        workspace.close(at: 0)

        XCTAssertFalse(workspace.applyDocumentOpen(original, startedFrom: startingState, activate: true))
        XCTAssertTrue(workspace.isLoneEmptyDefault)
    }

    func testAddOrActivateAppendsWhenWorkspaceHasContent() {
        var workspace = MarkdownDocumentWorkspace()
        let urlA = URL(fileURLWithPath: "/tmp/a.md")
        let urlB = URL(fileURLWithPath: "/tmp/b.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: urlA))
        workspace.addOrActivate(sampleDocument(named: "b.md", url: urlB))
        XCTAssertEqual(workspace.documents.count, 2)
        XCTAssertEqual(workspace.activeDocument.fileURL, urlB)
    }

    func testUpdateFileURLRepointsOpenTab() {
        var workspace = MarkdownDocumentWorkspace()
        let old = URL(fileURLWithPath: "/tmp/old.md")
        let new = URL(fileURLWithPath: "/tmp/new.md")
        workspace.addOrActivate(sampleDocument(named: "old.md", url: old))
        workspace.updateFileURLs(workspace.paths(below: old), movedTo: new)
        XCTAssertEqual(workspace.documents.first { $0.fileURL == new }?.fileURL, new)
        XCTAssertNil(workspace.documents.first { $0.fileURL == old })
    }

    /// A tab that kept the old path would write its text into a new file there.
    func testFilesInsideARenamedFolderFollowIt() {
        var workspace = MarkdownDocumentWorkspace()
        for path in ["/tmp/notes/a.md", "/tmp/notes/sub/b.md", "/tmp/notes-2/c.md"] {
            let url = URL(fileURLWithPath: path)
            workspace.addOrActivate(sampleDocument(named: url.lastPathComponent, url: url))
        }
        workspace.updateFileURLs(
            workspace.paths(below: URL(fileURLWithPath: "/tmp/notes", isDirectory: true)),
            movedTo: URL(fileURLWithPath: "/tmp/archive", isDirectory: true)
        )
        XCTAssertEqual(
            workspace.documents.compactMap(\.fileURL?.path),
            ["/tmp/archive/a.md", "/tmp/archive/sub/b.md", "/tmp/notes-2/c.md"]
        )
    }

    func testReopenedDocumentsReplaceOnlyAnUntouchedPlaceholder() {
        let reopened = ["a.md", "b.md"].map { sampleDocument(named: $0, url: URL(fileURLWithPath: "/tmp/\($0)")) }
        var fresh = MarkdownDocumentWorkspace()
        fresh.addReopened(reopened, active: reopened[1].sessionID, replacingPlaceholder: true)
        XCTAssertEqual(fresh.documents, reopened)
        XCTAssertEqual(fresh.activeDocument, reopened[1])

        var used = MarkdownDocumentWorkspace()
        used.addOrActivate(sampleDocument(named: "c.md", url: URL(fileURLWithPath: "/tmp/c.md")))
        let active = used.activeDocumentID
        used.addReopened(reopened, active: reopened[1].sessionID, replacingPlaceholder: true)
        XCTAssertEqual(used.documents.map(\.displayName), ["c.md", "a.md", "b.md"])
        XCTAssertEqual(used.activeDocumentID, active)
    }

    func testUpdateFileURLIsNoOpWhenFileNotOpen() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addOrActivate(sampleDocument(named: "a.md", url: URL(fileURLWithPath: "/tmp/a.md")))
        let before = workspace.documents
        workspace.updateFileURLs(
            workspace.paths(below: URL(fileURLWithPath: "/tmp/missing.md")), movedTo: URL(fileURLWithPath: "/tmp/x.md")
        )
        XCTAssertEqual(workspace.documents, before)
    }

    func testARenamedFolderTakesItsOpenDocumentsAlong() {
        var workspace = MarkdownDocumentWorkspace()
        for path in ["/tmp/Notes/a.md", "/tmp/Notes/Deep/b.md", "/tmp/Notes 2/c.md", "/tmp/Notes.md"] {
            workspace.addOrActivate(sampleDocument(
                named: (path as NSString).lastPathComponent, url: URL(fileURLWithPath: path)
            ))
        }
        workspace.updateFileURLs(
            workspace.paths(below: URL(fileURLWithPath: "/tmp/Notes")), movedTo: URL(fileURLWithPath: "/tmp/Work")
        )
        XCTAssertEqual(
            workspace.documents.compactMap(\.fileURL?.path),
            ["/tmp/Work/a.md", "/tmp/Work/Deep/b.md", "/tmp/Notes 2/c.md", "/tmp/Notes.md"]
        )
        XCTAssertEqual(workspace.documents.map(\.displayName), ["a.md", "b.md", "c.md", "Notes.md"])
    }

    func testAddOrActivateRefocusesExistingFile() {
        var workspace = MarkdownDocumentWorkspace()
        let urlA = URL(fileURLWithPath: "/tmp/a.md")
        let urlB = URL(fileURLWithPath: "/tmp/b.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: urlA))
        let firstTabID = workspace.activeDocumentID
        workspace.addOrActivate(sampleDocument(named: "b.md", url: urlB))
        XCTAssertEqual(workspace.activeIndex, 1)

        // Re-opening a.md focuses the existing tab rather than appending.
        workspace.addOrActivate(sampleDocument(named: "a.md", url: urlA, text: "Refreshed from disk"))
        XCTAssertEqual(workspace.documents.count, 2)
        XCTAssertEqual(workspace.activeIndex, 0)
        XCTAssertEqual(workspace.activeDocumentID, firstTabID)
        XCTAssertEqual(workspace.activeDocument.text, "Refreshed from disk")
    }

    func testAsynchronousRefreshKeepsTheOpenFileSession() {
        let url = URL(fileURLWithPath: "/tmp/open-note.md")
        let opened = sampleDocument(named: "open-note.md", url: url, text: "Before")
        var workspace = MarkdownDocumentWorkspace(initial: opened)
        workspace.addNew(sampleDocument(named: "Other"))
        let initial = workspace
        let refreshed = sampleDocument(named: "open-note.md", url: url, text: "After")

        XCTAssertTrue(workspace.applyDocumentOpen(refreshed, startedFrom: initial, activate: true))
        XCTAssertEqual(workspace.activeDocumentID, opened.sessionID)
        XCTAssertEqual(workspace.activeDocument.text, "After")
        XCTAssertEqual(workspace.activeDocument.savedText, "After")
        XCTAssertEqual(workspace.documents.count, 2)
    }

    func testAddOrActivatePreservesUnsavedEditsWhenReopeningOpenFile() {
        var workspace = MarkdownDocumentWorkspace()
        let url = URL(fileURLWithPath: "/tmp/notes.md")
        workspace.addOrActivate(sampleDocument(named: "notes.md", url: url, text: "body"))

        // The open tab gains unsaved edits (text diverges from savedText).
        var dirty = workspace.documents[0]
        dirty.text = "unsaved edits"
        XCTAssertTrue(workspace.replaceDocument(sessionID: dirty.sessionID, with: dirty))
        XCTAssertTrue(workspace.documents[0].isDirty)

        // Re-opening the same file (a fresh, clean load) must NOT discard them.
        workspace.addOrActivate(sampleDocument(named: "notes.md", url: url, text: "body"))
        XCTAssertEqual(workspace.documents.count, 1)
        XCTAssertEqual(workspace.documents[0].text, "unsaved edits")
        XCTAssertEqual(workspace.activeIndex, 0)
    }

    func testSetActiveByID() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addNew(sampleDocument(named: "A.md"))
        let aID = workspace.documents[1].sessionID
        workspace.addNew(sampleDocument(named: "B.md"))
        XCTAssertEqual(workspace.activeIndex, 2)

        workspace.setActive(id: aID)
        XCTAssertEqual(workspace.activeIndex, 1)
    }

    func testReplaceDocumentUpdatesTargetTabWithoutChangingActiveTab() {
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "A.md", text: "old A"))
        workspace.addNew(sampleDocument(named: "B.md", text: "old B"))
        let activeID = workspace.activeDocumentID
        let firstID = workspace.documents[0].sessionID
        var replacement = workspace.documents[0]
        replacement.text = "new A"

        XCTAssertTrue(workspace.replaceDocument(sessionID: firstID, with: replacement))

        XCTAssertEqual(workspace.documents[0].text, "new A")
        XCTAssertEqual(workspace.activeDocumentID, activeID)
    }

    func testReplaceDocumentReturnsFalseWhenTabIsNotOpen() {
        var workspace = MarkdownDocumentWorkspace()
        let before = workspace.documents

        XCTAssertFalse(workspace.replaceDocument(sessionID: UUID(), with: sampleDocument(named: "Missing.md")))
        XCTAssertEqual(workspace.documents, before)
    }

    func testLateDocumentUpdateCannotReplaceAnotherSessionOrResurrectClosedTab() {
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "A.md", text: "original"))
        workspace.addNew(sampleDocument(named: "Draft", text: "table"))
        var draft = workspace.activeDocument
        draft.text = "edited table"
        let fileID = workspace.documents[0].sessionID
        workspace.setActive(id: fileID)

        XCTAssertFalse(workspace.replaceDocument(sessionID: fileID, with: draft))
        XCTAssertTrue(workspace.replaceDocument(sessionID: draft.sessionID, with: draft))
        XCTAssertEqual(workspace.activeDocument.text, "original")
        XCTAssertEqual(workspace.documents[1].text, "edited table")

        workspace.close(at: 1)
        XCTAssertFalse(workspace.replaceDocument(sessionID: draft.sessionID, with: draft))
        XCTAssertEqual(workspace.activeDocument.text, "original")
    }

    func testApplyAutoSavedRoutesToOriginatingTabNotActiveTab() {
        // Untitled tab A schedules an autosave; the user switches to tab B; the
        // autosave then completes. The saved file URL/identity must land on tab
        // A, not be dropped because B is the active tab.
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "Untitled", url: nil))
        workspace.addNew(sampleDocument(named: "B.md", url: URL(fileURLWithPath: "/tmp/B.md")))
        let activeID = workspace.activeDocumentID // tab B is active

        var savedA = workspace.documents[0] // preserves tab A's sessionID
        savedA.fileURL = URL(fileURLWithPath: "/tmp/Untitled-123.md")
        savedA.isAutosavedUntitled = true

        let application = workspace
            .applyAutoSaved(savedA) { $0.sessionID == savedA.sessionID && $0.text == savedA.text }

        XCTAssertEqual(application, .appliedSnapshot)
        XCTAssertEqual(
            workspace.documents[0].fileURL,
            URL(fileURLWithPath: "/tmp/Untitled-123.md"),
            "tab A learns its autosave file URL even though B is active"
        )
        XCTAssertEqual(workspace.activeDocumentID, activeID, "the active tab is unchanged")
    }

    func testApplyAutoSavedIgnoresAClosedTab() {
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "A.md"))
        var saved = sampleDocument(named: "Ghost.md", url: URL(fileURLWithPath: "/tmp/ghost.md"))
        saved.isAutosavedUntitled = true
        XCTAssertEqual(
            workspace.applyAutoSaved(saved) { _ in true },
            .rejected,
            "an autosave for a tab that is no longer open is ignored"
        )
    }

    func testApplyAutoSavedRejectsStaleNonUntitledSnapshotWhenAcceptFails() {
        // A file-backed tab kept changing after the snapshot was taken: stale
        // metadata must not overwrite the live tab, and there is no untitled
        // destination to claim.
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "Untitled", url: nil))
        var savedA = workspace.documents[0]
        savedA.fileURL = URL(fileURLWithPath: "/tmp/Untitled-123.md")
        XCTAssertEqual(workspace.applyAutoSaved(savedA) { _ in false }, .rejected)
        XCTAssertNil(workspace.documents[0].fileURL, "a rejected autosave leaves the tab untouched")
    }

    func testApplyAutoSavedClaimsUntitledDestinationWhenSnapshotIsStale() {
        // The user kept typing during the write round trip, so the snapshot's
        // text no longer matches the live tab and `accept` fails. The untitled
        // autosave's destination URL is still attached to the live tab (its
        // newer text and dirty state preserved) so the one backing file is not
        // orphaned.
        let liveDocument = MarkdownDocument(
            displayName: "Untitled",
            text: "# Live newer text\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
        var workspace = MarkdownDocumentWorkspace(initial: liveDocument)
        var savedA = liveDocument
        savedA.text = "# Older snapshot\n"
        savedA.savedText = "# Older snapshot\n"
        savedA.fileURL = URL(fileURLWithPath: "/tmp/Untitled-abc.md")
        savedA.isAutosavedUntitled = true

        let application = workspace.applyAutoSaved(savedA) { _ in false }

        XCTAssertEqual(application, .claimedDestination)
        XCTAssertEqual(
            workspace.documents[0].fileURL,
            URL(fileURLWithPath: "/tmp/Untitled-abc.md"),
            "the live tab claims the session-stable autosave destination"
        )
        XCTAssertEqual(
            workspace.documents[0].text,
            "# Live newer text\n",
            "the live newer text is preserved; the stale snapshot does not overwrite it"
        )
        XCTAssertTrue(workspace.documents[0].isAutosavedUntitled)
        XCTAssertTrue(workspace.documents[0].isDirty, "the tab stays dirty against its newer text")
    }

    func testApplyAutoSavedDoesNotReclaimDestinationOnceTabHasAFile() {
        // A tab that already saved to a real file (fileURL set) must not have a
        // late untitled-autosave completion re-point it at the autosave folder.
        let realURL = URL(fileURLWithPath: "/tmp/Report.md")
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "Report.md", url: realURL))
        var savedA = workspace.documents[0]
        savedA.fileURL = URL(fileURLWithPath: "/tmp/Untitled-abc.md")
        savedA.isAutosavedUntitled = true

        let application = workspace.applyAutoSaved(savedA) { _ in false }

        XCTAssertEqual(application, .rejected)
        XCTAssertEqual(workspace.documents[0].fileURL, realURL, "the real file URL is left intact")
    }

    func testCloseAdjustsActiveIndex() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addNew(sampleDocument(named: "A.md"))
        workspace.addNew(sampleDocument(named: "B.md"))
        // [default, A, B], active = 2 (B)
        workspace.close(at: 1) // remove A
        XCTAssertEqual(workspace.documents.count, 2)
        XCTAssertEqual(workspace.activeIndex, 1)
        XCTAssertEqual(workspace.activeDocument.displayName, "B.md")
    }

    func testCloseActiveTabFallsBackToNeighbor() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addNew(sampleDocument(named: "A.md"))
        workspace.addNew(sampleDocument(named: "B.md"))
        // active = 2 (B)
        workspace.close(at: 2)
        XCTAssertEqual(workspace.documents.count, 2)
        XCTAssertEqual(workspace.activeIndex, 1)
        XCTAssertEqual(workspace.activeDocument.displayName, "A.md")
    }

    func testClosingLastDocumentInsertsEmptyDefault() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.close(at: 0)
        XCTAssertEqual(workspace.documents.count, 1)
        XCTAssertEqual(workspace.activeIndex, 0)
        XCTAssertTrue(workspace.isLoneEmptyDefault)
    }

    func testCloseCanRecordFileForReopen() {
        var workspace = MarkdownDocumentWorkspace()
        let url = URL(fileURLWithPath: "/tmp/a.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: url))

        workspace.close(at: 0, recordForReopen: true)

        XCTAssertEqual(workspace.recentlyClosedDocuments.map(\.fileURL), [url])
    }

    func testReopenLastClosedRestoresMostRecentDocumentAndReplacesPlaceholder() {
        var workspace = MarkdownDocumentWorkspace()
        let url = URL(fileURLWithPath: "/tmp/a.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: url))
        workspace.close(at: 0, recordForReopen: true)

        XCTAssertTrue(workspace.isLoneEmptyDefault)
        XCTAssertTrue(workspace.reopenLastClosed())

        XCTAssertEqual(workspace.documents.count, 1)
        XCTAssertEqual(workspace.activeDocument.fileURL, url)
        XCTAssertTrue(workspace.recentlyClosedDocuments.isEmpty)
    }

    func testReopenLastClosedUsesStackOrder() {
        var workspace = MarkdownDocumentWorkspace()
        let urlA = URL(fileURLWithPath: "/tmp/a.md")
        let urlB = URL(fileURLWithPath: "/tmp/b.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: urlA))
        workspace.addOrActivate(sampleDocument(named: "b.md", url: urlB))

        workspace.close(at: 0, recordForReopen: true)
        workspace.close(at: 0, recordForReopen: true)

        XCTAssertTrue(workspace.reopenLastClosed())
        XCTAssertEqual(workspace.activeDocument.fileURL, urlB)
    }

    func testReopenLastClosedDoesNotOverwriteAlreadyOpenFileTab() {
        var workspace = MarkdownDocumentWorkspace()
        let url = URL(fileURLWithPath: "/tmp/a.md")
        workspace.addOrActivate(sampleDocument(named: "a.md", url: url, text: "old"))
        workspace.close(at: 0, recordForReopen: true)
        workspace.addOrActivate(sampleDocument(named: "a.md", url: url, text: "current"))

        XCTAssertTrue(workspace.reopenLastClosed())

        XCTAssertEqual(workspace.documents.count, 1)
        XCTAssertEqual(workspace.activeDocument.text, "current")
        XCTAssertTrue(workspace.recentlyClosedDocuments.isEmpty)
    }

    func testReopenLastClosedReturnsFalseWhenEmpty() {
        var workspace = MarkdownDocumentWorkspace()

        XCTAssertFalse(workspace.reopenLastClosed())
        XCTAssertTrue(workspace.isLoneEmptyDefault)
    }

    func testBlankDefaultDocumentIsNotRevertable() {
        let workspace = MarkdownDocumentWorkspace()

        XCTAssertFalse(workspace.canRevertActiveDocument)
    }

    func testDirtyUntitledDocumentIsRevertable() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.activeDocument.text = "# Draft\n"

        XCTAssertTrue(workspace.canRevertActiveDocument)
    }

    func testFileBackedDocumentIsRevertableEvenWhenClean() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let workspace = MarkdownDocumentWorkspace(
            initial: sampleDocument(named: "Notes.md", url: url, text: "# Notes\n")
        )

        XCTAssertTrue(workspace.canRevertActiveDocument)
    }

    func testNextTabIndexWrapsAroundAtEnd() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addNew(sampleDocument(named: "A.md"))
        workspace.addNew(sampleDocument(named: "B.md"))
        // [default, A, B], active=2. "next" should wrap to 0.
        let next = (workspace.activeIndex + 1) % workspace.documents.count
        XCTAssertEqual(next, 0)
    }

    func testPreviousTabIndexWrapsAroundAtStart() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.addNew(sampleDocument(named: "A.md"))
        // [default, A], active=1. Move back to 0, then wrap to 1.
        workspace.setActive(id: workspace.documents[0].sessionID)
        let prev = (workspace.activeIndex + workspace.documents.count - 1) % workspace.documents.count
        XCTAssertEqual(prev, workspace.documents.count - 1)
    }

    func testActiveDocumentSetterMutatesActiveSlot() {
        var workspace = MarkdownDocumentWorkspace()
        workspace.activeDocument.text = "hello"
        XCTAssertEqual(workspace.documents[0].text, "hello")
    }

    func testHasSaveableDocumentsTracksDirtyAndAutosavedTabs() {
        var workspace = MarkdownDocumentWorkspace(initial: sampleDocument(named: "Clean.md"))
        XCTAssertFalse(workspace.hasSaveableDocuments)

        workspace.activeDocument.text = "changed"
        XCTAssertTrue(workspace.hasSaveableDocuments)

        workspace.activeDocument.savedText = "changed"
        XCTAssertFalse(workspace.hasSaveableDocuments)

        workspace.addNew(MarkdownDocument(
            displayName: "Untitled",
            text: "draft",
            fileURL: nil,
            savedText: "draft",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        ))
        XCTAssertTrue(workspace.hasSaveableDocuments)
    }
}

@MainActor
final class MarkdownDocumentWorkspaceAutosaveBaselineTests: XCTestCase {
    /// The user keeps typing during an autosave round trip, so the saved snapshot
    /// no longer matches the live tab and cannot replace it. The disk already holds
    /// the snapshot, so the tab's saved baseline must advance to it: otherwise the
    /// next autosave reads the disk, finds text the tab never recorded, and
    /// reports a conflict that was never external.
    func testRejectedSnapshotStillAdvancesTheSavedBaselineOfAFileBackedTab() {
        let url = URL(fileURLWithPath: "/tmp/note.md")
        let live = MarkdownDocument(
            displayName: "note.md",
            text: "# Typed a bit more\n",
            fileURL: url,
            savedText: "# Original\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 100)
        )
        var workspace = MarkdownDocumentWorkspace(initial: live)
        var snapshot = live
        snapshot.text = "# Typed\n"
        snapshot.savedText = "# Typed\n"
        snapshot.loadedFileModificationDate = Date(timeIntervalSince1970: 200)

        let application = workspace.applyAutoSaved(snapshot) { _ in false }

        XCTAssertEqual(application, .advancedBaseline)
        XCTAssertEqual(workspace.documents[0].text, "# Typed a bit more\n", "the live text is never replaced")
        XCTAssertEqual(workspace.documents[0].savedText, "# Typed\n", "the baseline matches what is on disk")
        XCTAssertEqual(workspace.documents[0].loadedFileModificationDate, Date(timeIntervalSince1970: 200))
        XCTAssertTrue(workspace.documents[0].isDirty, "the newer typing is still unsaved")
    }

    func testRejectedSnapshotForADifferentFileDoesNotTouchTheBaseline() {
        let live = MarkdownDocument(
            displayName: "note.md",
            text: "# Live\n",
            fileURL: URL(fileURLWithPath: "/tmp/note.md"),
            savedText: "# Original\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 100)
        )
        var workspace = MarkdownDocumentWorkspace(initial: live)
        var snapshot = live
        snapshot.fileURL = URL(fileURLWithPath: "/tmp/elsewhere.md")
        snapshot.savedText = "# Elsewhere\n"

        XCTAssertEqual(workspace.applyAutoSaved(snapshot) { _ in false }, .rejected)
        XCTAssertEqual(workspace.documents[0].savedText, "# Original\n")
    }

    /// Characterizes the failure the baseline advance prevents: with the stale
    /// baseline left in place, the disk (holding the first autosave) no longer
    /// matches what the tab recorded, so the next autosave reports a conflict.
    func testStaleBaselineMakesTheNextAutosaveReportAFalseConflict() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutosaveBaseline-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("note.md")
        try "# Original\n".write(to: file, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        var live = try service.load(file)
        let controller = DocumentAutoSaveController(saveDocument: { document, url in
            try service.save(&document, to: url)
        })

        live.text = "# Typed\n"
        XCTAssertNotNil(controller.autoSave(live).document)
        live.text = "# Typed and then some\n"
        let second = controller.autoSave(live)

        XCTAssertNil(second.document)
        XCTAssertEqual(
            second.externalChange?.fingerprint.exists,
            true,
            "the unadvanced baseline reads as an external modification"
        )
    }

    /// End to end with real files: autosave, a rejected apply because typing
    /// continued, then the NEXT autosave must succeed instead of reporting that
    /// the file changed on disk.
    func testSecondAutosaveSucceedsAfterTheFirstApplyWasRejected() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutosaveBaseline-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("note.md")
        try "# Original\n".write(to: file, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var live = try service.load(file)
        let controller = DocumentAutoSaveController(saveDocument: { document, url in
            try service.save(&document, to: url)
        })

        live.text = "# Typed\n"
        let firstResult = controller.autoSave(live)
        let firstSaved = try XCTUnwrap(firstResult.document, "the first autosave writes")

        live.text = "# Typed and then some\n"
        var workspace = MarkdownDocumentWorkspace(initial: live)
        let application = workspace.applyAutoSaved(firstSaved) { current in
            controller.shouldApply(firstSaved, to: current)
        }
        XCTAssertEqual(application, .advancedBaseline)

        let secondResult = controller.autoSave(workspace.documents[0])

        XCTAssertNil(secondResult.externalChange, "no false external-change conflict")
        XCTAssertNil(secondResult.alert)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "# Typed and then some\n")
    }
}

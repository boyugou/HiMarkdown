import AppKit
import XCTest
@testable import HiMarkdown

/// A renamed or moved file or folder, while windows write in it and afterwards.
final class MovedFileTests: HiddenWindowsTestCase {
    // MARK: No write overlaps with the change

    func testNoWindowWritesInAFolderWhileItIsRenamed() async throws {
        for beforeWriting in [false, true] {
            let a = try app.file("notes/a.md", "First"), b = try app.file("notes/b.md", "Second")
            let first = try await app.open(.files([a]), showing: ["a.md"])
            let second = try await app.open(.files([b]), showing: ["b.md"])
            let begunBefore = app.disk.savesBegun.count
            app.disk.holdNextSave(of: a, beforeWriting: beforeWriting)
            app.disk.holdNextSave(of: b, beforeWriting: beforeWriting)
            try app.type(" one", in: first)
            try app.type(" one", in: second)
            try await app.wait("both windows write") { Set(self.app.disk.saving) == ["a.md", "b.md"] }
            try app.type(" two", in: second)

            app.rename(app.url("notes"), to: "archive")
            app.disk.letGo(b)
            try await app.wait("the second window has written") { self.app.disk.saving == ["a.md"] }
            try await app.waitForDebounce()
            XCTAssertEqual(app.disk.savesBegun.count, begunBefore + 2, "no new save begins while the first one lasts")
            XCTAssertTrue(app.exists(app.url("notes")), "the folder waits for the first window")

            app.disk.letGo(a)
            let newB = app.url("archive/b.md")
            try await app.wait("the waiting text goes to the new place") { self.app.text(of: newB) == "Second one two" }
            XCTAssertEqual(app.text(of: app.url("archive/a.md")), "First one")
            XCTAssertFalse(app.exists(app.url("notes")), "nothing is written to the old place")

            try app.type(" three", in: second)
            try await app.wait("saving goes on") { self.app.text(of: newB) == "Second one two three" }
            XCTAssertEqual(app.reports, [])
            app.relaunch()
            try FileManager.default.removeItem(at: app.url("archive"))
        }
    }

    func testADocumentOpenedDuringTheWaitIsNotWrittenEither() async throws {
        let a = try app.file("notes/a.md", "First"), b = try app.file("notes/b.md", "Second")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        app.disk.holdNextSave(of: a)
        try app.type(" one", in: first)
        try await app.wait("the first window writes") { self.app.disk.saving == ["a.md"] }
        app.rename(app.url("notes"), to: "archive")

        let second = try await app.open(.files([b]), showing: ["b.md"])
        try app.type(" late", in: second)
        try await app.waitForDebounce()
        XCTAssertEqual(app.disk.savesBegun, ["a.md"])
        app.disk.letGo(a)
        try await app.wait("it is saved at the new place") {
            self.app.text(of: self.app.url("archive/b.md")) == "Second late"
        }
        XCTAssertFalse(app.exists(app.url("notes")))
    }

    func testASaveCommandDuringTheWaitGoesToTheNewPlace() async throws {
        let (window, a, b, _) = try await twoTabs()
        app.disk.holdNextSave(of: b)
        try app.type(" one", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }
        app.rename(b, to: "c.md")
        try app.type(" two", in: window)
        app.command(.saveHiMarkdownDocument, in: window)
        app.disk.letGo(b)
        try await app
            .wait("it is saved at the new place") { self.app.text(of: self.app.url("c.md")) == "Second one two" }
        XCTAssertFalse(app.exists(b))
        XCTAssertEqual(app.text(of: a), "First")
        XCTAssertEqual(app.reports, [])
    }

    func testARenameIsDoneEvenIfTheWindowThatWritesCloses() async throws {
        let a = try app.file("notes/a.md", "First"), b = try app.file("notes/b.md", "Second")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        let second = try await app.open(.files([b]), showing: ["b.md"])
        app.disk.holdNextSave(of: a)
        try app.type(" one", in: first)
        try await app.wait("the first window writes") { self.app.disk.saving == ["a.md"] }
        app.rename(app.url("notes"), to: "archive")
        try app.type(" text", in: second)

        XCTAssertFalse(try app.close(first), "the window waits for its save")
        app.disk.letGo(a)
        try await app.wait("the folder is renamed") { self.app.exists(self.app.url("archive/a.md")) }
        try await app.wait("the other window saves again") {
            self.app.text(of: self.app.url("archive/b.md")) == "Second text"
        }
        XCTAssertEqual(app.windows.windows.count, 1)
        XCTAssertFalse(app.exists(app.url("notes")))
    }

    func testAFailedRenameLetsSavingGoOn() async throws {
        let (window, _, b, _) = try await twoTabs()
        app.disk.holdNextSave(of: b)
        try app.type(" one", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }
        try app.type(" two", in: window)
        app.rename(b, to: "a.md")
        app.disk.letGo(b)
        try await app.wait("the rename is refused") { self.app.reports.count == 1 }
        try await app.wait("the text is saved where it was") { self.app.text(of: b) == "Second one two" }
        XCTAssertEqual(app.text(of: app.url("a.md")), "First")
    }

    func testARenameDuringASaveKeepsTextAndUndo() async throws {
        let a = try app.file("a.md", "First"), b = app.url("b.md")
        let window = try await app.open(.files([a]), showing: ["a.md"])
        app.disk.holdNextSave(of: a)
        try app.type(" one", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["a.md"] }
        try app.type(" two", in: window)
        app.rename(a, to: "b.md")
        XCTAssertEqual(window.names, ["a.md"], "it waits for the save")
        app.disk.letGo(a)
        try await app.wait("saved at the new place") { self.app.text(of: b) == "First one two" }

        let editor = try app.editor(in: window)
        editor.undoManager?.undo()
        XCTAssertNotEqual(window.active?.text, "First one two", "the rename keeps the undo history")
        try await app.wait("the undone text is saved") { self.app.text(of: b) == window.active?.text }
        XCTAssertFalse(app.exists(a))
    }

    func testAConflictStaysAConflictAfterARename() async throws {
        let (window, _, b, _) = try await twoTabs()
        app.disk.holdNextSave(of: b, beforeWriting: true)
        try app.type(" mine", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }
        app.rename(b, to: "c.md")
        try "Second, theirs".write(to: b, atomically: true, encoding: .utf8)
        app.disk.letGo(b)
        try await app.wait("the file is renamed") { window.names == ["a.md", "c.md"] }
        try app.type(" too", in: window)
        try await app.waitForDebounce()
        XCTAssertEqual(app.text(of: app.url("c.md")), "Second, theirs", "the other text is not overwritten")
        XCTAssertEqual(window.active?.text, "Second mine too")
    }

    // MARK: Everything follows

    func testDocumentsFollowAFolderThatWasOpenedThroughALink() async throws {
        _ = try app.file("real/notes/a.md", "First")
        _ = try app.file("real/notes/sub/b.md", "Second")
        let link = app.url("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app.url("real"))
        try await checkFollowing(
            [link.appendingPathComponent("notes/a.md"), app.url("real/notes/sub/b.md")],
            whenRenaming: link.appendingPathComponent("notes"), savedAt: "real/archive/sub/b.md"
        )
    }

    func testDocumentsFollowAFolderSpelledWithOtherCapitals() async throws {
        _ = try app.file("Notes/a.md", "First")
        _ = try app.file("Notes/b.md", "Second")
        try XCTSkipUnless(app.exists(app.url("notes/a.md")), "the volume tells capitals apart")
        try await checkFollowing(
            [app.url("notes/a.md"), app.url("NOTES/b.md")], whenRenaming: app.url("Notes"), savedAt: "archive/b.md"
        )
    }

    func testDocumentsFollowAFolderThatIsNamedWithOtherCapitals() async throws {
        let a = try app.file("Notes/a.md", "First"), b = try app.file("Notes/b.md", "Second")
        try XCTSkipUnless(app.exists(app.url("notes/a.md")), "the volume tells capitals apart")
        try await checkFollowing([a, b], whenRenaming: app.url("NOTES"), savedAt: "archive/b.md")
    }

    /// A link in the folder leads to a file outside of it, and moves with the folder.
    func testADocumentOpenedThroughALinkInTheFolderFollows() async throws {
        let outside = try app.file("outside/b.md", "Second")
        let a = try app.file("notes/a.md", "First"), link = app.url("notes/link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        try await checkFollowing([a, link], whenRenaming: app.url("notes"), savedAt: "outside/b.md")
    }

    private func checkFollowing(_ files: [URL], whenRenaming folder: URL, savedAt path: String) async throws {
        let window = try await app.open(.files(files), showing: files.map(\.lastPathComponent))
        app.rename(folder, to: "archive")
        XCTAssertFalse(app.exists(folder))
        for url in window.documents.compactMap(\.fileURL) {
            XCTAssertTrue(app.exists(url), "\(url.path) does not exist")
            XCTAssertTrue(url.pathComponents.contains("archive"), url.path)
        }
        try app.type(" edited", in: window)
        try await app
            .wait("the edit is saved at the new place") { self.app.text(of: self.app.url(path)) == "Second edited" }
        XCTAssertFalse(app.exists(folder), "nothing is written to the old place")
        XCTAssertEqual(app.reports, [])
    }

    func testTheFolderOfAnotherWindowFollows() async throws {
        let c = try app.file("root/notes/c.md", "Third")
        let notes = app.url("root/notes"), archive = app.url("root/archive")
        let window = try await app.open(.files([c], folder: app.folder(notes)), showing: ["c.md"])
        XCTAssertEqual(window.actions?.session().folderPath, notes.path)
        app.rename(notes, to: "archive")
        XCTAssertEqual(window.actions?.session().folderPath, archive.path)
        XCTAssertEqual(window.documents.map(\.fileURL?.path), [archive.appendingPathComponent("c.md").path])

        app.rename(app.url("root"), to: "place")
        XCTAssertEqual(window.actions?.session().folderPath, app.url("place/archive").path)
    }

    func testAReopenedDocumentFollows() async throws {
        let a = try app.file("a.md", "First"), b = try app.file("sub/b.md", "Second")
        let window = try await app.open(.files([a, b]), showing: ["a.md", "b.md"])
        app.command(.closeHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["a.md"])
        app.rename(app.url("sub"), to: "archive")
        app.command(.reopenClosedHiMarkdownDocument, in: window)
        XCTAssertEqual(window.active?.fileURL?.path, app.url("archive/b.md").path)
    }

    func testAFileThatIsStillBeingReadFollows() async throws {
        let a = try app.file("notes/a.md", "First")
        app.disk.holdNextLoad(of: a)
        app.windows.open(.files([a]))
        try await app.waitForDebounce()
        app.rename(app.url("notes"), to: "archive")
        app.disk.letGo(a)
        try await app.wait("it is open") { self.app.windows.windows.last?.names == ["a.md"] }
        XCTAssertEqual(app.windows.windows.last?.active?.fileURL?.path, app.url("archive/a.md").path)
    }

    /// The sandbox lets a new process open only what a bookmark gives.
    func testFollowedDocumentsReturnAtTheNextLaunch() async throws {
        let a = try app.file("root/a.md", "First"), b = try app.file("root/sub/b.md", "Second")
        app.disk.sandbox(giving: [app.url("root")])
        let window = try await app.open(.files([a, b]), showing: ["a.md", "b.md"])
        app.rename(app.url("root/sub"), to: "archive")
        app.rename(a, to: "c.md")
        try app.type(" edited", in: window)
        try await app.wait("saved") { self.app.text(of: self.app.url("root/archive/b.md")) == "Second edited" }

        app.windows.finishSessions()
        app.relaunch()
        app.disk.sandbox(giving: [])
        let returned = try app.returnWindow(window.id)
        try await app.wait("both are back") { returned.texts == ["First", "Second edited"] }
        XCTAssertEqual(
            returned.documents.map(\.fileURL?.canonicalDocumentPath),
            [app.url("root/c.md"), app.url("root/archive/b.md")].map(\.canonicalDocumentPath)
        )
    }

    func testAnotherFileAtTheOldPlaceIsNotMistakenForTheRenamedOne() async throws {
        let a = try app.file("a.md", "First")
        let window = try await app.open(.files([a]), showing: ["a.md"])
        app.rename(a, to: "b.md")
        _ = try app.file("a.md", "Another")
        app.command(.openHiMarkdownFileURL, in: window, object: a)
        try await app.wait("both are open") { window.texts == ["First", "Another"] }
        XCTAssertEqual(window.names, ["b.md", "a.md"])
    }

    // MARK: Names that are taken

    /// The tab has the only copy of its text. Another file at its place would replace it.
    func testARenameDoesNotTakeTheNameOfAnOpenDocumentWhoseFileIsGone() async throws {
        let plan = try app.file("plan.md", "The only copy"), other = try app.file("other.md", "Something else")
        let sibling = try app.file("folder/plan.md", "Something else")
        let window = try await app.open(.files([plan]), showing: ["plan.md"])
        try FileManager.default.removeItem(at: plan)
        for name in ["plan", "Plan.md"] {
            app.rename(other, to: name)
            XCTAssertTrue(app.exists(other), "\(name) was given away")
        }
        XCTAssertEqual(app.reports.count, 2)

        // A folder takes the names of all files that are open in it.
        let inFolder = try await app.open(.files([sibling]), showing: ["plan.md"])
        try FileManager.default.removeItem(at: app.url("folder"))
        _ = try app.file("new/plan.md", "Something else")
        app.rename(app.url("new"), to: "folder")
        XCTAssertTrue(app.exists(app.url("new/plan.md")))
        try await app.waitForDebounce()
        XCTAssertEqual(window.texts, ["The only copy"])
        XCTAssertEqual(inFolder.texts, ["Something else"])
    }

    func testSaveAsDoesNotReplaceADocumentOfAnotherWindow() async throws {
        let plan = try app.file("plan.md", "The only copy"), other = try app.file("other.md", "Something else")
        _ = try await app.open(.files([plan]), showing: ["plan.md"])
        let window = try await app.open(.files([other]), showing: ["other.md"])
        for isGone in [false, true] {
            if isGone { try FileManager.default.removeItem(at: plan) }
            // The extension is added to what the person enters.
            for name in ["plan.md", "plan"] {
                app.saveLocation = app.url(name)
                app.command(.saveHiMarkdownDocumentAs, in: window)
                XCTAssertEqual(app.reports.last, "plan.md is open elsewhere")
            }
            XCTAssertEqual(app.text(of: plan), isGone ? nil : "The only copy")
        }
        XCTAssertEqual(app.reports.count, 4)
        XCTAssertEqual(window.names, ["other.md"])
    }

    func testAWikilinkToAnOpenDocumentWhoseFileIsGoneShowsItsTab() async throws {
        let a = try app.file("root/a.md", "First"), plan = try app.file("root/plan.md", "The only copy")
        let window = try await app.open(
            .files([plan, a], folder: app.folder(app.url("root"))), showing: ["plan.md", "a.md"]
        )
        try FileManager.default.removeItem(at: plan)
        app.command(.openHiMarkdownWikilink, in: window, object: plan)
        XCTAssertEqual(window.active?.text, "The only copy")
        XCTAssertFalse(app.exists(plan), "no empty file takes its place")
    }
}

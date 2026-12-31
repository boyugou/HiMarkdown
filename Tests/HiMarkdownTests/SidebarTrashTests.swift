import AppKit
import XCTest
@testable import HiMarkdown

/// Move to Trash asks nothing, because the sidebar can take it back.
final class SidebarTrashTests: SidebarWindowTestCase {
    private let undo = #selector(SidebarOutlineView.undo), redo = #selector(SidebarOutlineView.redo)

    private func openForTrash() async throws -> (DocumentWindow, SidebarOutlineView, SidebarActions) {
        let (window, outline) = try await openTwo()
        let list = try XCTUnwrap(outline.delegate as? SidebarListController)
        return (window, outline, list.actions)
    }

    func testAFileReturnsFromTheTrash() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        actions.moveToTrash(file)
        XCTAssertFalse(app.exists(file))
        XCTAssertEqual(app.trash.items.map { app.text(of: $0) }, [text])
        // The tab does not follow the file into the Trash.
        XCTAssertEqual(window.documents.first?.fileURL?.path, file.path)
        XCTAssertEqual(window.texts.first, text)
        XCTAssertTrue(isEnabled(undo, in: outline).0)
        XCTAssertTrue(isEnabled(undo, in: outline).title.contains(L("Move to Trash")))

        outline.undo(nil)
        XCTAssertEqual(app.text(of: file), text)
        XCTAssertEqual(app.trash.items, [])
        XCTAssertFalse(isEnabled(undo, in: outline).0)

        outline.redo(nil)
        XCTAssertFalse(app.exists(file))
        // It has another place in the Trash this time.
        outline.undo(nil)
        XCTAssertEqual(app.text(of: file), text)
        XCTAssertTrue(isEnabled(redo, in: outline).0)
        XCTAssertEqual(window.documents.first?.fileURL?.path, file.path)
        XCTAssertEqual(app.reports, [])
    }

    /// What somebody writes meanwhile stays in the tab, and is saved once the file is back.
    func testATabSavesNothingWhileItsFileIsInTheTrash() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        actions.showDocument(try XCTUnwrap(window.documents.first).sessionID)
        try await app.wait("the file is in the editor") { try self.app.editor(in: window).string == self.text }
        actions.moveToTrash(file)
        try app.type(" More.", in: window)
        try await app.waitForDebounce()
        XCTAssertFalse(app.exists(file))
        XCTAssertEqual(app.trash.items.map { app.text(of: $0) }, [text])
        XCTAssertEqual(window.texts.first, text + " More.")

        outline.undo(nil)
        XCTAssertEqual(app.text(of: file), text)
        try await app.wait("the tab is saved") { self.app.text(of: file) == self.text + " More." }
        XCTAssertEqual(app.reports, [])
    }

    func testTheTabOfAnotherWindowIsSavedAgain() async throws {
        let (_, outline, actions) = try await openForTrash()
        let file = try app.file("c/Third.md", "Third")
        let other = try await app.open(.files([file]), showing: ["Third.md"])
        try await app.wait("the file is in the editor") { try self.app.editor(in: other).string == "Third" }
        actions.moveToTrash(file)
        try app.type(" More.", in: other)
        try await app.waitForDebounce()
        XCTAssertFalse(app.exists(file))
        outline.undo(nil)
        try await app.wait("the tab is saved") { self.app.text(of: file) == "Third More." }
    }

    func testAFileGoesToTheTrashAfterItIsWritten() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        actions.showDocument(try XCTUnwrap(window.documents.first).sessionID)
        try await app.wait("the file is in the editor") { try self.app.editor(in: window).string == self.text }
        app.disk.holdNextSave(of: file, beforeWriting: true)
        try app.type(" More.", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["Plan.md"] }
        actions.moveToTrash(file)
        XCTAssertTrue(app.exists(file))
        app.disk.letGo(file)
        try await app.wait("the file is in the Trash") { !self.app.exists(file) }
        XCTAssertEqual(app.trash.items.map { app.text(of: $0) }, [text + " More."])
        outline.undo(nil)
        try await app.wait("the file is back") { self.app.text(of: file) == self.text + " More." }
        XCTAssertEqual(app.trash.items, [])
    }

    func testAFolderReturnsWithEverythingInIt() async throws {
        let (window, outline, actions) = try await openForTrash()
        let inner = try app.file("b/deep/Inner.md", "Inner")
        actions.moveToTrash(app.url("b"))
        XCTAssertFalse(app.exists(app.url("b")))
        outline.undo(nil)
        XCTAssertEqual(app.text(of: inner), "Inner")
        XCTAssertEqual(app.text(of: app.url("b/Other.md")), "Other")
        XCTAssertEqual(window.documents.last?.fileURL?.path, app.url("b/Other.md").path)
        XCTAssertEqual(app.reports, [])
    }

    func testTheChangeBeforeItCanBeTakenBack() async throws {
        let (_, outline, actions) = try await openForTrash()
        app.newName = "Itinerary"
        actions.rename(app.url("a/Plan.md"))
        actions.moveToTrash(app.url("a/Itinerary.md"))
        outline.undo(nil)
        XCTAssertEqual(app.text(of: app.url("a/Itinerary.md")), text)
        try await app.wait("the name can be taken back") { self.isEnabled(self.undo, in: outline).0 }
        outline.undo(nil)
        try await app.wait("the old name") { self.app.text(of: self.app.url("a/Plan.md")) == self.text }
        XCTAssertFalse(app.exists(app.url("a/Itinerary.md")))
    }

    /// The tab is not to blame, and the file can still return once there is room for it.
    func testAFileThatHasTakenThePlaceIsNotReplaced() async throws {
        let (_, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        actions.moveToTrash(file)
        _ = try app.file("a/Plan.md", "Another")
        outline.undo(nil)
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertTrue(app.reports[0].contains(String(
            format: L("Could not put “%@” back. It is still in the Trash."),
            "Plan.md"
        )))
        XCTAssertEqual(app.text(of: file), "Another")
        XCTAssertEqual(app.trash.items.map { app.text(of: $0) }, [text])

        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(isEnabled(undo, in: outline).0)
        outline.undo(nil)
        XCTAssertEqual(app.text(of: file), text)
        XCTAssertEqual(app.reports.count, 1)
    }

    func testNothingReturnsFromAnEmptiedTrash() async throws {
        let (_, outline, actions) = try await openForTrash()
        actions.moveToTrash(app.url("a/map.png"))
        XCTAssertTrue(isEnabled(undo, in: outline).0)
        try app.trash.empty()
        XCTAssertFalse(isEnabled(undo, in: outline).0)
    }

    /// The system uses a name again once the Trash has been emptied.
    func testAnotherFileInTheTrashIsNotTakenForTheOldOne() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        actions.moveToTrash(file)
        let place = try XCTUnwrap(app.trash.items.first)
        try FileManager.default.removeItem(at: place)
        try "Another".write(to: place, atomically: true, encoding: .utf8)
        XCTAssertFalse(isEnabled(undo, in: outline).0)
        outline.undo(nil)
        XCTAssertEqual(app.text(of: place), "Another")
        XCTAssertFalse(app.exists(file))
        XCTAssertEqual(window.texts.first, text)
        XCTAssertEqual(app.reports, [])
    }

    func testAnEmptiedTrashLeavesTheChangesBefore() async throws {
        let (_, outline, actions) = try await openForTrash()
        let picture = app.url("a/map.png")
        actions.move([picture], app.url("b"))
        actions.moveToTrash(app.url("a/Plan.md"))
        actions.moveToTrash(app.url("b/Other.md"))
        try app.trash.empty()
        XCTAssertTrue(isEnabled(undo, in: outline).0)
        XCTAssertTrue(isEnabled(undo, in: outline).title.contains(L("Move")))
        XCTAssertFalse(isEnabled(undo, in: outline).title.contains(L("Move to Trash")))
        outline.undo(nil)
        try await app.wait("the picture is back") { self.app.exists(picture) }
        XCTAssertFalse(isEnabled(undo, in: outline).0)
        XCTAssertEqual(app.reports, [])
    }

    func testADiskCanBeAwayForAWhile() async throws {
        let (_, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        actions.moveToTrash(file)
        let places = [app.url("a"), app.trash.directory]
        for place in places { try FileManager.default.moveItem(at: place, to: place.appendingPathExtension("away")) }
        XCTAssertFalse(isEnabled(undo, in: outline).0)
        for place in places { try FileManager.default.moveItem(at: place.appendingPathExtension("away"), to: place) }
        XCTAssertTrue(isEnabled(undo, in: outline).0)
        outline.undo(nil)
        XCTAssertEqual(app.text(of: file), text)
        XCTAssertEqual(app.reports, [])
    }

    /// Other files have the names that the deleted one had before.
    func testTheEarlierPlacesOfADeletedFileAreForgotten() async throws {
        let (_, outline, actions) = try await openForTrash()
        app.newName = "Itinerary"
        actions.rename(app.url("a/Plan.md"))
        try await app.wait("the links are looked for") { self.isEnabled(self.undo, in: outline).0 }
        actions.move([app.url("a/Itinerary.md")], app.url("b"))
        actions.moveToTrash(app.url("b/Itinerary.md"))
        try app.trash.empty()
        let others = [try app.file("a/Itinerary.md", "One"), try app.file("b/Itinerary.md", "Two")]
        XCTAssertFalse(isEnabled(undo, in: outline).0)
        outline.undo(nil)
        XCTAssertEqual(others.map { app.text(of: $0) }, ["One", "Two"])
    }

    /// Its document is in the Trash as well, and Undo returns the last one first.
    func testALinkThatLeadsNowhereReturns() async throws {
        let (_, outline, actions) = try await openForTrash()
        let link = app.url("a/Link.md"), file = app.url("a/Plan.md")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "Plan.md")
        actions.moveToTrash(file)
        actions.moveToTrash(link)
        outline.undo(nil)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "Plan.md")
        outline.undo(nil)
        XCTAssertEqual(app.text(of: file), text)
        XCTAssertEqual(app.text(of: link), text)
        XCTAssertEqual(app.reports, [])
    }

    /// A new page or picture beside the document would stand in the way of the folder.
    func testNothingIsMadeInAFolderThatIsInTheTrash() async throws {
        let (window, outline, actions) = try await openForTrash()
        let folder = app.url("b")
        try await app.wait("the document") { window.active?.displayName == "Other.md" }
        actions.moveToTrash(folder)
        try app.follow("New", in: window)
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertNil(MarkdownImageImporter.saveImageData(
            Data([1]), suggestedExtension: "png", alongside: folder.appendingPathComponent("Other.md")
        ))
        XCTAssertFalse(app.exists(folder))
        outline.undo(nil)
        XCTAssertEqual(app.text(of: folder.appendingPathComponent("Other.md")), "Other")
        XCTAssertEqual(app.reports.count, 1)
    }

    func testADiskWithoutATrashAsksFirst() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("a/Plan.md")
        app.trash.isMissing = true
        actions.moveToTrash(file)
        XCTAssertEqual(app.askedAboutDeletion, ["Plan.md"])
        XCTAssertEqual(app.text(of: file), text)

        app.deletesForGood = true
        actions.moveToTrash(file)
        XCTAssertFalse(app.exists(file))
        XCTAssertFalse(isEnabled(undo, in: outline).0)
        XCTAssertEqual(window.texts.first, text)
        XCTAssertEqual(app.reports, [])
    }

    /// The list needs a moment until it no longer shows the file.
    func testPressingTheKeysTwiceMovesOneFile() async throws {
        let (_, outline, actions) = try await openForTrash()
        let file = app.url("a/map.png")
        actions.moveToTrash(file)
        actions.moveToTrash(file)
        XCTAssertEqual(app.reports, [])
        XCTAssertEqual(app.trash.items.count, 1)
        outline.undo(nil)
        XCTAssertTrue(app.exists(file))
    }

    func testAFileStaysInTheTrashWhenItsFolderIsGone() async throws {
        let (_, outline, actions) = try await openForTrash()
        actions.moveToTrash(app.url("a/Plan.md"))
        try FileManager.default.removeItem(at: app.url("a"))
        outline.undo(nil)
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertEqual(app.trash.items.map { app.text(of: $0) }, [text])
    }

    /// In the Trash it leads nowhere.
    func testARelativeLinkReturns() async throws {
        let (_, outline, actions) = try await openForTrash()
        let link = app.url("a/Link.md")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "Plan.md")
        actions.moveToTrash(link)
        XCTAssertFalse(app.exists(link))
        XCTAssertTrue(isEnabled(undo, in: outline).0)
        outline.undo(nil)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "Plan.md")
        XCTAssertEqual(app.text(of: app.url("a/Plan.md")), text)
        XCTAssertEqual(app.reports, [])
    }

    func testADocumentInAFolderThatIsInTheTrashIsSavedWhenThatReturns() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("b/Other.md")
        try await app.wait("the file is in the editor") { try self.app.editor(in: window).string == "Other" }
        actions.moveToTrash(app.url("b"))
        try app.type(" More.", in: window)
        try await app.waitForDebounce()
        XCTAssertFalse(app.exists(app.url("b")))
        let trashed = try XCTUnwrap(app.trash.items.first).appendingPathComponent("Other.md")
        XCTAssertEqual(app.text(of: trashed), "Other")
        outline.undo(nil)
        try await app.wait("the tab is saved") { self.app.text(of: file) == "Other More." }
    }

    /// Somebody who chooses the old place wants the file there again.
    func testSaveAsPutsTheTextAtTheOldPlace() async throws {
        let (window, outline, actions) = try await openForTrash()
        let file = app.url("b/Other.md")
        actions.moveToTrash(file)
        app.saveLocation = file
        app.command(.saveHiMarkdownDocumentAs, in: window)
        try await app.wait("the file is there again") { self.app.text(of: file) == "Other" }
        XCTAssertEqual(app.reports, [])
        outline.undo(nil)
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertEqual(app.trash.items.count, 1)

        // Save, too, asks for a place once the notice has said that the file is gone.
        try FileManager.default.removeItem(at: file)
        app.windows.lookForFileChanges()
        try app.type(" More.", in: window)
        try await app.waitForDebounce()
        XCTAssertFalse(app.exists(file))
        app.saveLocation = app.url("b/New.md")
        app.command(.saveHiMarkdownDocument, in: window)
        try await app.wait("the text has a new file") { self.app.text(of: self.app.url("b/New.md")) == "Other More." }
    }

    func testTheFolderIsClosedWhileTheFileIsBeingWritten() async throws {
        let (window, _, actions) = try await openForTrash()
        let file = app.url("b/Other.md")
        try await app.wait("the file is in the editor") { try self.app.editor(in: window).string == "Other" }
        app.disk.holdNextSave(of: file, beforeWriting: true)
        try app.type(" More.", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["Other.md"] }
        actions.moveToTrash(file)
        actions.closeFolder()
        app.disk.letGo(file)
        try await app.wait("the file is in the Trash") { !self.app.exists(file) }
        XCTAssertEqual(app.trash.items.map { app.text(of: $0) }, ["Other More."])
        XCTAssertFalse(window.folderUndo.canUndo)
        XCTAssertEqual(window.texts.last, "Other More.")
        XCTAssertEqual(app.reports, [])
    }

    // MARK: The keys act on the file that the person means

    private func openWithFiles(_ names: [String]) async throws -> (DocumentWindow, SidebarOutlineView, SidebarActions) {
        for name in names { _ = try app.file(name, name) }
        return try await openForTrash()
    }

    private var trashedTexts: [String?] { app.trash.items.map { app.text(of: $0) } }

    func testTheKeysFollowAFileToItsNewName() async throws {
        let (_, outline, actions) = try await openWithFiles(["Draft.md", "Yarn.md", "Zebra.md"])
        try select("Draft.md", in: outline)
        app.newName = "Zoo"
        actions.rename(app.url("Draft.md"))
        try await app.wait("the new name") { self.names(in: outline).contains("Zoo.md") }
        XCTAssertEqual(selection(in: outline), "Zoo.md")
        XCTAssertTrue(pressCommandDelete(in: outline))
        XCTAssertEqual(trashedTexts, ["Draft.md"])
    }

    func testTheKeysTakeTheFileThatUndoHasBroughtBack() async throws {
        let (_, outline, _) = try await openWithFiles(["Draft.md", "Yarn.md"])
        try select("Draft.md", in: outline)
        XCTAssertTrue(pressCommandDelete(in: outline))
        try await app.wait("the file is gone") { !self.names(in: outline).contains("Draft.md") }
        outline.undo(nil)
        try await app.wait("the file is back") { self.names(in: outline).contains("Draft.md") }
        XCTAssertEqual(selection(in: outline), "Draft.md")
        XCTAssertTrue(pressCommandDelete(in: outline))
        XCTAssertEqual(trashedTexts, ["Draft.md"])
    }

    func testTheKeysTakeNoSecondFile() async throws {
        let (_, outline, _) = try await openWithFiles(["Draft.md", "Yarn.md"])
        try select("Draft.md", in: outline)
        pressCommandDelete(in: outline)
        try await app.wait("the file is gone") { !self.names(in: outline).contains("Draft.md") }
        XCTAssertEqual(outline.selectedRow, -1)
        XCTAssertFalse(pressCommandDelete(in: outline))
        XCTAssertEqual(trashedTexts, ["Draft.md"])
    }

    func testTheFileOfAClosedTabStaysSelected() async throws {
        let (window, outline, actions) = try await openWithFiles(["Draft.md", "Yarn.md"])
        for name in ["Yarn.md", "Draft.md"] {
            try select(name, in: outline)
            actions.openFiles([app.url(name)], nil)
            try await app.wait("\(name) is open") { window.active?.displayName == name }
        }
        outline.window?.makeFirstResponder(outline)
        try select("Draft.md", in: outline)
        actions.closeDocument(try XCTUnwrap(window.active?.sessionID))
        try await app.wait("another tab is active") { window.active?.displayName == "Yarn.md" }
        XCTAssertEqual(selection(in: outline), "Draft.md")
        XCTAssertTrue(pressCommandDelete(in: outline))
        XCTAssertEqual(trashedTexts, ["Draft.md"])
    }
}

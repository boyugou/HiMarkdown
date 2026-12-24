import AppKit
import XCTest
@testable import HiMarkdown

/// File > Rename, Move To and Duplicate in whole windows that are never shown.
final class DocumentFileCommandsTests: HiddenWindowsTestCase {
    func testTheOpenDocumentFollowsItsFile() async throws {
        let old = try app.file("Plan.md", "The plan"), new = app.url("Done/Itinerary.md")
        try FileManager.default.createDirectory(at: app.url("Done"), withIntermediateDirectories: true)
        let window = try await app.open(.files([old]), showing: ["Plan.md"])

        app.newName = "Itinerary"
        app.command(.renameHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["Itinerary.md"])
        app.newFolder = app.url("Done")
        app.command(.moveHiMarkdownDocument, in: window)
        XCTAssertEqual(window.documents[0].fileURL?.path, new.path)

        // What is typed next belongs to the new place, and the old one stays away.
        try app.type(" for spring", in: window)
        try await app.wait("the autosave") { self.app.text(of: new) == "The plan for spring" }
        XCTAssertFalse(app.exists(old))
        XCTAssertFalse(app.exists(app.url("Itinerary.md")))
        XCTAssertEqual(app.reports, [])
    }

    func testAMoveWaitsForASaveAndTakesACompositionAlong() async throws {
        let (window, _, b, _) = try await twoTabs()
        try FileManager.default.createDirectory(at: app.url("Done"), withIntermediateDirectories: true)
        app.disk.holdNextSave(of: b)
        try app.type(" one ", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["b.md"] }
        try app.compose("\u{4F60}", in: window)
        app.newFolder = app.url("Done")
        app.command(.moveHiMarkdownDocument, in: window)
        XCTAssertTrue(app.exists(b), "it waits for the save")
        app.disk.letGo(b)
        try await app.wait("the text is saved at the new place") {
            self.app.text(of: self.app.url("Done/b.md")) == "Second one \u{4F60}"
        }
        XCTAssertFalse(app.exists(b))
    }

    func testCancelingChangesNothing() async throws {
        let file = try app.file("Plan.md", "The plan")
        let window = try await app.open(.files([file]), showing: ["Plan.md"])
        app.command(.renameHiMarkdownDocument, in: window)
        app.command(.moveHiMarkdownDocument, in: window)
        // Moving to the folder it is in is the same, however that is spelled.
        app.newFolder = app.directory.appendingPathComponent("../\(app.directory.lastPathComponent)")
        app.command(.moveHiMarkdownDocument, in: window)
        XCTAssertEqual(window.documents[0].fileURL?.path, file.path)
        XCTAssertEqual(app.text(of: file), "The plan")
        XCTAssertEqual(app.reports, [])
    }

    func testAPlaceThatADocumentHasIsRefused() async throws {
        let (window, _, b, _) = try await twoTabs()
        let other = try await app.open(.files([try app.file("Done/b.md", "The only copy")]), showing: ["b.md"])
        try FileManager.default.removeItem(at: app.url("Done/b.md"))
        app.newFolder = app.url("Done")
        app.command(.moveHiMarkdownDocument, in: window)
        app.newName = "a"
        app.command(.renameHiMarkdownDocument, in: window)
        XCTAssertEqual(app.reports, ["b.md is open elsewhere", "a.md is open elsewhere"])
        XCTAssertEqual(app.text(of: b), "Second")
        XCTAssertFalse(app.exists(app.url("Done/b.md")))
        XCTAssertEqual(other.texts, ["The only copy"])
    }

    /// The sandbox lets the app write a file it was given, but not add a name to
    /// a folder it was not given.
    func testAFileOfAForeignFolderIsRenamedAfterTheSystemAsked() async throws {
        let old = try app.file("Locked/Plan.md", "The plan"), folder = old.deletingLastPathComponent()
        let window = try await app.open(.files([old]), showing: ["Plan.md"])
        func lock(_ isLocked: Bool) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: isLocked ? 0o555 : 0o755], ofItemAtPath: folder.path
            )
        }
        try lock(true)
        defer { try? lock(false) }
        app.newName = "Itinerary"
        var asked: [String] = []
        app.confirmPlace = { asked.append($0.path); return nil }
        app.command(.renameHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["Plan.md"], "canceling the question leaves the file")

        app.confirmPlace = { place in
            asked.append(place.path)
            try? lock(false)
            return folder.appendingPathComponent("Confirmed.md")
        }
        app.command(.renameHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["Confirmed.md"])
        XCTAssertEqual(asked, Array(repeating: folder.appendingPathComponent("Itinerary.md").path, count: 2))
        XCTAssertEqual(app.text(of: folder.appendingPathComponent("Confirmed.md")), "The plan")
        XCTAssertEqual(app.reports, [])
    }

    func testAMovedDocumentReturnsAtTheNextLaunch() async throws {
        let a = try app.file("a.md", "First")
        try FileManager.default.createDirectory(at: app.url("Done"), withIntermediateDirectories: true)
        app.disk.sandbox(giving: [app.directory])
        let window = try await app.open(.files([a]), showing: ["a.md"])
        app.newFolder = app.url("Done")
        app.command(.moveHiMarkdownDocument, in: window)
        app.windows.finishSessions()
        app.relaunch()
        app.disk.sandbox(giving: [])
        let returned = try app.returnWindow(window.id)
        try await app.wait("it is back") { returned.texts == ["First"] }
        XCTAssertEqual(
            returned.active?.fileURL?.canonicalDocumentPath, app.url("Done/a.md").canonicalDocumentPath
        )
    }

    func testDuplicateMakesAFileBesideTheFirst() async throws {
        let file = try app.file("Plan.md", "The plan\r\n![A fox](fox.png)")
        _ = try app.file("Plan copy.md", "Another")
        let window = try await app.open(.files([file]), showing: ["Plan.md"])
        app.disk.holdNextSave(of: file, beforeWriting: true)
        try app.type("New: ", in: window)
        app.command(.duplicateHiMarkdownDocument, in: window)
        try await app.wait("the copy is open") { window.names == ["Plan.md", "Plan copy 2.md"] }
        let copy = try XCTUnwrap(window.active), text = window.documents[0].text
        XCTAssertTrue(text.contains("New: "), "the text of the editor and not of the file")
        XCTAssertEqual(copy.fileURL?.canonicalDocumentPath, app.url("Plan copy 2.md").canonicalDocumentPath)
        XCTAssertEqual(copy.text, text)
        XCTAssertFalse(copy.isDirty)
        XCTAssertEqual(
            app.text(of: app.url("Plan copy 2.md")), window.documents[0].lineEnding.normalizedTextForSaving(text)
        )
        XCTAssertEqual(app.text(of: app.url("Plan copy.md")), "Another")

        app.disk.letGo(file)
        try await app.wait("the editor of the copy") { try self.app.editor(in: window).string == text }
        try app.type(" and more", in: window)
        try await app.wait("the copy is saved") {
            self.app.text(of: self.app.url("Plan copy 2.md"))?.contains(" and more") == true
        }
        XCTAssertFalse(app.text(of: file)?.contains(" and more") == true)
    }

    func testDuplicateWhereNoFileCanBeAddedIsAnUnsavedDocument() async throws {
        let file = try app.file("locked/Plan.md", "The plan\r\nin two lines")
        let window = try await app.open(.files([file]), showing: ["Plan.md"])
        let folder = file.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        app.command(.duplicateHiMarkdownDocument, in: window)
        XCTAssertEqual(window.names, ["Plan.md", "Plan copy.md"])
        let copy = try XCTUnwrap(window.active)
        XCTAssertNil(copy.fileURL)
        XCTAssertTrue(copy.isDirty)
        XCTAssertEqual(copy.text, window.documents[0].text)
        XCTAssertEqual(copy.lineEnding, window.documents[0].lineEnding)
    }
}

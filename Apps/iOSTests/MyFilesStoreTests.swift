import EditorKit
import UIKit
import XCTest
@testable import HiMarkdowniOS
@testable import MarkdownRender

/// The My Files store's listing/sorting and create/rename/delete/move rules over
/// a temporary directory — the data layer behind the custom file browser.
final class MyFilesStoreTests: XCTestCase {
    private var root: URL!
    private let store = MyFilesStore()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testListsFoldersFirstThenMarkdownOnly() throws {
        try store.createDocument(named: "note", in: root)
        try store.createFolder(named: "Folder", in: root)
        // A non-Markdown file must be ignored by the Markdown browser.
        try Data("x".utf8).write(to: root.appendingPathComponent("image.png"))

        let items = store.items(in: root, sort: .name, ascending: true)
        XCTAssertEqual(items.map(\.displayName), ["Folder", "note"], "folders sort ahead of documents; .png is hidden")
        XCTAssertTrue(items[0].isDirectory)
        XCTAssertFalse(items[1].isDirectory)
    }

    func testCreateDocumentSeedsTemplateAndUniquifiesName() throws {
        let first = try store.createDocument(named: "Draft", in: root)
        XCTAssertEqual(first.pathExtension, "md")
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "# \n", "seeded with the empty-H1 template")

        let second = try store.createDocument(named: "Draft", in: root)
        XCTAssertEqual(second.deletingPathExtension().lastPathComponent, "Draft 2", "a collision gets a numeric suffix")
    }

    func testDeletedDocumentWaitsInTheTrashOfTheFilesApp() throws {
        let documents = MyFilesStore.documentsRoot
        let url = try store.createDocument(named: "Keepsake", in: documents, contents: "# Important\n")
        let item = MyFilesItem(url: url, isDirectory: false, modifiedDate: .now, size: 0)
        let place = try store.trash(item)
        defer { try? FileManager.default.removeItem(at: place) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(place.path(inside: documents)?.first, ".Trash")
        XCTAssertFalse(store.items(in: documents, sort: .name, ascending: true).contains { $0.url == place })

        try store.relocate(place, to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Important\n")
        try store.deletePermanently(item)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testListsEveryKindOfMarkdownFileAndWhatIsOnlyInTheCloud() throws {
        for name in ["a.md", "b.markdown", "c.txt", "d.png", ".hidden.md"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(name))
        }
        try Data().write(to: root.appendingPathComponent(".Far away.md.icloud"))
        let items = store.items(in: root, sort: .name, ascending: true)
        XCTAssertEqual(items.map(\.displayName), ["a", "b.markdown", "c.txt", "Far away"])
        XCTAssertEqual(items.map(\.isDownloaded), [true, true, true, false])
        XCTAssertEqual(items.last?.url, root.appendingPathComponent("Far away.md"), "opening it asks for the real name")

        let found = MyFilesSearchEngine().search("far", in: [root])
        XCTAssertEqual(found.map(\.item.displayName), ["Far away"])
        XCTAssertTrue(MyFilesSearchEngine().search("hidden", in: [root]).isEmpty)
    }

    /// A name is one name. It never leads to another folder or hides the file.
    func testTypedNamesStayInTheirFolder() throws {
        try store.createFolder(named: "Work", in: root)
        for (typed, name) in [
            ("Work/Note", "Work Note.md"), ("10/12 meeting", "10 12 meeting.md"), ("../escaped", "escaped.md"),
            (".hidden", "hidden.md"), ("a:b", "a b.md")
        ] {
            let note = try store.createDocument(named: "Note", in: root)
            let renamed = try store.rename(
                MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0), to: typed
            )
            XCTAssertEqual(renamed.lastPathComponent, name)
            XCTAssertEqual(renamed.deletingLastPathComponent().standardizedFileURL, root.standardizedFileURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path))
        }
        XCTAssertEqual(try store.createFolder(named: "Work/Sub", in: root).lastPathComponent, "Work Sub")
        XCTAssertEqual(try store.createDocument(named: "../up", in: root).lastPathComponent, "up.md")
    }

    /// Two shortcuts, or a shortcut and a window, can ask for the same name at once.
    func testDocumentsCreatedAtTheSameMomentDoNotReplaceEachOther() throws {
        let root = try XCTUnwrap(root)
        for round in 0..<20 {
            DispatchQueue.concurrentPerform(iterations: 3) { number in
                _ = try? MyFilesStore().createDocument(named: "Log \(round)", in: root, contents: "note \(number)\n")
            }
        }
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 60)
        XCTAssertEqual(Set(try files.map { try String(contentsOf: $0, encoding: .utf8) }).count, 3)
    }

    /// No path leads from My Files to a folder elsewhere, so links are left as they are.
    func testMovingToAnotherPlaceKeepsTheLinksAsWritten() throws {
        let trip = try store.createFolder(named: "Trip", in: root)
        let text = "![Map](map.png) and [other](other.md)\n"
        let note = try store.createDocument(named: "day", in: trip, contents: text)
        let inbox = try store.createFolder(named: "Inbox", in: MyFilesStore.documentsRoot)
        defer { try? FileManager.default.removeItem(at: inbox) }
        let item = MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0)
        let moved = try XCTUnwrap(store.move([item], into: inbox, outsideFolders: [trip]).places[note])
        XCTAssertEqual(try String(contentsOf: moved, encoding: .utf8), text)
    }

    func testCreateFolderUniquifies() throws {
        _ = try store.createFolder(named: "Work", in: root)
        let second = try store.createFolder(named: "Work", in: root)
        XCTAssertEqual(second.lastPathComponent, "Work 2")
    }

    func testCaseOnlyRenameChangesTheNameInPlace() throws {
        let doc = try store.createDocument(named: "notes", in: root, contents: "keep me")
        let item = MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0)
        let renamed = try store.rename(item, to: "Notes")
        XCTAssertEqual(renamed.lastPathComponent, "Notes.md")
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: root.path),
            ["Notes.md"],
            "the file carries the new case and no temporary name is left behind"
        )
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), "keep me")
    }

    func testRenameDocumentKeepsMarkdownExtension() throws {
        let doc = try store.createDocument(named: "old", in: root)
        let item = MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0)
        let renamed = try store.rename(item, to: "new title")
        XCTAssertEqual(renamed.lastPathComponent, "new title.md", "a bare new name still saves as .md")
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
    }

    func testSortByModifiedDescendingPutsNewestFirst() throws {
        let a = try store.createDocument(named: "a", in: root)
        let b = try store.createDocument(named: "b", in: root)
        // Make `a` newer than `b`.
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 100)],
            ofItemAtPath: a.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -100)],
            ofItemAtPath: b.path
        )

        let items = store.items(in: root, sort: .modified, ascending: false)
        XCTAssertEqual(items.map(\.displayName), ["a", "b"], "newest modified first")
    }

    func testRenameKeepsAnotherExtensionUnlessOneIsTyped() throws {
        let list = root.appendingPathComponent("list.txt")
        try Data("x".utf8).write(to: list)
        let item = MyFilesItem(url: list, isDirectory: false, modifiedDate: .now, size: 0)
        let renamed = try store.rename(item, to: "groceries v1.2")
        XCTAssertEqual(renamed.lastPathComponent, "groceries v1.2.txt")
        let again = MyFilesItem(url: renamed, isDirectory: false, modifiedDate: .now, size: 0)
        XCTAssertEqual(try store.rename(again, to: "groceries.md").lastPathComponent, "groceries.md")
    }

    func testMovingNoteKeepsItsSharedImageAndRelativeLink() throws {
        let source = try store.createFolder(named: "South station", in: root)
        let target = try store.createFolder(named: "Destination", in: root)
        let photo = source.appendingPathComponent("map.jpeg")
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 8)).jpegData(withCompressionQuality: 0.9) {
            $0.fill(CGRect(x: 0, y: 0, width: 12, height: 8))
        }
        try jpeg.write(to: photo)
        let note = try store.createDocument(named: "Index", in: source, contents: """
        ![Map](./map.jpeg)
        [Survey](Note%20details.md#survey)
        """)
        let other = try store.createDocument(named: "Still here", in: source, contents: "![Map](map.jpeg)")
        _ = try store.createDocument(named: "Note details", in: source, contents: "# Survey")

        let moved = try store.move(
            MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0), into: target
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
        XCTAssertEqual(try String(contentsOf: moved, encoding: .utf8), """
        ![Map](../South%20station/map.jpeg)
        [Survey](../South%20station/Note%20details.md#survey)
        """)
        XCTAssertEqual(try Data(contentsOf: photo), jpeg)
        let movedText = try String(contentsOf: moved, encoding: .utf8)
        let rendered = MarkdownAttributeRenderer().render(movedText, width: 400, imageBaseURL: target)
        let alt = (movedText as NSString).range(of: "Map").location
        XCTAssertNotNil(rendered.attribute(.hiMarkdownImagePreview, at: alt, effectiveRange: nil))
        XCTAssertEqual(try String(contentsOf: other, encoding: .utf8), "![Map](map.jpeg)")
    }

    /// It can mean a note at the new place, or an address on a website.
    func testMovingNoteKeepsALinkWithoutAFileAndWhatIsAttachedToTheNote() throws {
        let source = try store.createFolder(named: "Source", in: root)
        let target = try store.createFolder(named: "Target", in: root)
        _ = try store.createDocument(named: "Other", in: source)
        let note = try store.createDocument(
            named: "Index", in: source, contents: "[Other](Other.md) [later](later.md) [issues](../../issues)"
        )
        XCTAssertEqual(setxattr(note.path, "com.example.note", "kept", 4, 0, 0), 0)
        let moved = try store.move(fileItem(note), into: target)
        XCTAssertEqual(
            try String(contentsOf: moved, encoding: .utf8),
            "[Other](../Source/Other.md) [later](later.md) [issues](../../issues)"
        )
        XCTAssertEqual(getxattr(moved.path, "com.example.note", nil, 0, 0, 0), 4)
    }

    private func note(_ target: String, from directory: String) throws -> LinkedNote? {
        try store.note(for: XCTUnwrap(MarkdownWikilink(target: target)), from: [directory], in: root)
    }

    func testAWikilinkFindsItsNoteAnywhereOrMakesOne() throws {
        let travel = try store.createFolder(named: "Travel", in: root)
        let work = try store.createFolder(named: "Work", in: root)
        let budget = try store.createDocument(named: "Budget", in: work, contents: "Money")

        let found = try XCTUnwrap(try note("budget#Food", from: "Travel"))
        XCTAssertNil(found.newNote)
        XCTAssertEqual(found.heading, "#food")
        XCTAssertTrue(found.url.isSameFile(as: budget))
        let made = try XCTUnwrap(try note("Version 2.1", from: "Travel"))
        XCTAssertEqual(made.newNote, NewNote())
        XCTAssertTrue(made.url.isSameFile(as: travel.appendingPathComponent("Version 2.1.md")))
        XCTAssertNil(try note("version 2.1", from: "Travel")?.newNote)
        XCTAssertNil(try note("map.png", from: "Travel"))
        XCTAssertEqual(try String(contentsOf: budget, encoding: .utf8), "Money")

        let next = try XCTUnwrap(try note("plans/2027/Next", from: "Travel"))
        XCTAssertEqual(next.newNote?.folders.map(\.lastPathComponent), ["plans", "2027"])
        try Data("x".utf8).write(to: travel.appendingPathComponent("plans/Other.md"))
        store.discardIfWithoutText(try XCTUnwrap(next.newNote), at: next.url)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: travel.path).sorted(), [
            "Version 2.1.md", "plans", "plans/Other.md"
        ])
    }

    /// A hidden file at any level hides nothing else, and a file that is only in iCloud exists.
    func testHiddenFilesDoNotHideNotes() throws {
        for folder in ["A", "A/B", "A/B/C", "D"] {
            let url = root.appendingPathComponent(folder)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url.appendingPathComponent("In \(url.lastPathComponent).md"))
        }
        for file in [".DS_Store", ".gitignore", "A/.DS_Store", "A/B/.hidden", "A/B/C/.zz", "D/.Cloud.md.icloud"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(file))
        }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".git/objects"), withIntermediateDirectories: true
        )
        try Data("x".utf8).write(to: root.appendingPathComponent(".git/objects/Note.md"))
        try store.createFolder(named: "Empty", in: root)
        let content = store.content(of: root)
        XCTAssertEqual(Set(content.documents), [
            ["A", "In A.md"], ["A", "B", "In B.md"], ["A", "B", "C", "In C.md"], ["D", "In D.md"], ["D", "Cloud.md"]
        ])
        XCTAssertEqual(Set(content.folders), [["A"], ["A", "B"], ["A", "B", "C"], ["D"], ["Empty"]])
        XCTAssertNil(content.error)
        XCTAssertEqual(try note("empty/New", from: "A")?.url.deletingLastPathComponent().lastPathComponent, "Empty")
    }

    func testNothingIsMadeWhileAFolderCannotBeRead() throws {
        let closed = try store.createFolder(named: "Closed", in: root)
        _ = try store.createDocument(named: "Open", in: root, contents: "Text")
        try Data("x".utf8).write(to: closed.appendingPathComponent("Secret.md"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path) }
        XCTAssertNotNil(try note("Open", from: "Other"))
        XCTAssertThrowsError(try note("Secret", from: "Other"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Other/Secret.md").path))
        XCTAssertThrowsError(try store.note(
            for: XCTUnwrap(MarkdownWikilink(target: "Any")), from: [], in: root.appendingPathComponent("Gone")
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Gone").path))
    }

    func testBatchMoveFollowsCollisionResolvedNoteAndKeepsOriginalBOMAndLineEndings() throws {
        let source = try store.createFolder(named: "Source", in: root)
        let destination = try store.createFolder(named: "Destination", in: root)
        let existing = try store.createDocument(named: "Route", in: destination, contents: "Existing note")
        _ = try store.createDocument(named: "Route 2", in: destination)
        let route = try store.createDocument(named: "Route", in: source, contents: "[Back](./Index.md)")
        let index = try store.createDocument(named: "Index", in: source, contents: "")
        let first = "[Route](<./Route.md#north%20shore> \"Route notes\")\r\n"
        let expected = "[Route](<Route%203.md#north%20shore> \"Route notes\")\r\n"
        let bom = Data([0xFF, 0xFE])
        try (bom + XCTUnwrap(first.data(using: .utf16LittleEndian))).write(to: index)

        let moved = try store.move([fileItem(index), fileItem(route)], into: destination).places

        let movedRoute = try XCTUnwrap(moved[route])
        XCTAssertEqual(movedRoute.lastPathComponent, "Route 3.md")
        let movedIndex = try XCTUnwrap(moved[index])
        let expectedBytes = try bom + XCTUnwrap(expected.data(using: .utf16LittleEndian))
        XCTAssertEqual(try Data(contentsOf: movedIndex), expectedBytes)
        XCTAssertEqual(try String(contentsOf: movedRoute, encoding: .utf8), "[Back](./Index.md)")
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "Existing note")
    }

    func testMovingFolderKeepsInternalPathsAndRebasesReferencesOutsideTheFolder() throws {
        let folder = try store.createFolder(named: "Folder", in: root)
        let nested = try store.createFolder(named: "Nested", in: folder)
        let destination = try store.createFolder(named: "Destination", in: root)
        let image = folder.appendingPathComponent("photo.png")
        try Data([2]).write(to: image)
        _ = try store.createDocument(named: "Shared", in: root)
        _ = try store.createDocument(
            named: "Note", in: nested, contents: "![Local](../photo.png)\n[Shared](../../Shared.md)"
        )

        let moved = try store.move(
            MyFilesItem(url: folder, isDirectory: true, modifiedDate: .now, size: 0), into: destination
        )

        XCTAssertEqual(try Data(contentsOf: moved.appendingPathComponent("photo.png")), Data([2]))
        XCTAssertEqual(
            try String(contentsOf: moved.appendingPathComponent("Nested/Note.md"), encoding: .utf8),
            "![Local](../photo.png)\n[Shared](../../../Shared.md)"
        )
    }

    /// On a device, the list of files has `/private` before their paths, and the system leaves that
    /// out for places that exist. A place that a file is about to get does not exist yet.
    func testLinksStayRelativeInAFolderThatHasTwoSpellings() throws {
        let place = URL(fileURLWithPath: "/tmp/HiMarkdownTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: place) }
        for folder in ["trip/days", "archive"] {
            try FileManager.default.createDirectory(
                at: place.appendingPathComponent(folder), withIntermediateDirectories: true
            )
        }
        for (name, text) in [
            "Budget.md": "", "trip/Plan.md": "[b](../Budget.md) [d](days/One.md)",
            "trip/days/One.md": "[p](../Plan.md)",
            "First.md": "[s](Second.md) [b](Budget.md) [me](First.md#a)", "Second.md": "[f](First.md)"
        ] {
            try Data(text.utf8).write(to: place.appendingPathComponent(name))
        }
        let items = store.items(in: place, sort: .name, ascending: true)
        XCTAssertTrue(items.allSatisfy { $0.url.path.hasPrefix("/private/tmp/") })
        let archive = try XCTUnwrap(items.first { $0.displayName == "archive" })
        _ = try store.move(items.filter { ["trip", "First", "Second"].contains($0.displayName) }, into: archive.url)

        func text(_ name: String) throws -> String {
            try String(
                contentsOf: place.appendingPathComponent("archive").appendingPathComponent(name),
                encoding: .utf8
            )
        }
        XCTAssertEqual(try text("trip/Plan.md"), "[b](../../Budget.md) [d](days/One.md)")
        XCTAssertEqual(try text("trip/days/One.md"), "[p](../Plan.md)")
        XCTAssertEqual(try text("First.md"), "[s](Second.md) [b](../Budget.md) [me](First.md#a)")
        XCTAssertEqual(try text("Second.md"), "[f](First.md)")
    }

    /// Nobody can change a link in a note whose text is not here, so the person hears about it.
    func testMovingReturnsTheNotesThatAreOnlyInTheCloud() throws {
        let destination = try store.createFolder(named: "Destination", in: root)
        let folder = try store.createFolder(named: "Trip", in: root)
        let away = try store.createDocument(named: "Away", in: folder, contents: "[Shared](../Shared.md)")
        let here = try store.createDocument(named: "Here", in: folder, contents: "[Shared](../Shared.md)")
        _ = try store.createDocument(named: "Shared", in: root)
        let store = MyFilesStore(isOnlyInCloud: { $0.lastPathComponent == away.lastPathComponent })

        let moved = try store.move(
            [MyFilesItem(url: folder, isDirectory: true, modifiedDate: .now, size: 0)], into: destination
        )

        let new = try XCTUnwrap(moved.places[folder])
        XCTAssertEqual(moved.unread.map(\.path), [new.appendingPathComponent("Away.md").path])
        XCTAssertEqual(
            try String(contentsOf: new.appendingPathComponent("Away.md"), encoding: .utf8), "[Shared](../Shared.md)"
        )
        XCTAssertEqual(
            try String(contentsOf: new.appendingPathComponent(here.lastPathComponent), encoding: .utf8),
            "[Shared](../../Shared.md)"
        )
    }

    func testBatchMoveRollsBackAlreadyMovedFilesIfALaterRenameFails() throws {
        let source = try store.createFolder(named: "Source", in: root)
        let destination = try store.createFolder(named: "Destination", in: root)
        let original = "[Note](Second.md)"
        let first = try store.createDocument(named: "First", in: source, contents: original)
        let second = try store.createDocument(named: "Second", in: source)
        let manager = FailsOneMoveFileManager(blockedSource: second)

        XCTAssertThrowsError(try MyFilesStore(fileManager: manager).move(
            [fileItem(first), fileItem(second)],
            into: destination
        ))

        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), original)
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
    }

    private func fileItem(_ url: URL) -> MyFilesItem {
        MyFilesItem(url: url, isDirectory: false, modifiedDate: .now, size: 0)
    }

    func testMoveIntoFolder() throws {
        let doc = try store.createDocument(named: "movable", in: root)
        let folder = try store.createFolder(named: "Dest", in: root)
        let moved = try store.move(MyFilesItem(url: doc, isDirectory: false, modifiedDate: .now, size: 0), into: folder)
        XCTAssertEqual(moved.deletingLastPathComponent().lastPathComponent, "Dest")
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
        XCTAssertEqual(store.directChildCount(of: folder), 1)
    }

    func testFolderSubtitleCountsChildren() throws {
        let folder = try store.createFolder(named: "Box", in: root)
        try store.createDocument(named: "one", in: folder)
        try store.createDocument(named: "two", in: folder)
        XCTAssertEqual(store.directChildCount(of: folder), 2)
    }
}

private final class FailsOneMoveFileManager: FileManager, @unchecked Sendable {
    let blockedSource: URL

    init(blockedSource: URL) { self.blockedSource = blockedSource }

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if srcURL == blockedSource { throw CocoaError(.fileWriteNoPermission) }
        try super.moveItem(at: srcURL, to: dstURL)
    }
}

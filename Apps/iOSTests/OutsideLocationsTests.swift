import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Files and folders outside the app's own folder are opened in place and found again
/// at the next launch.
@MainActor
final class OutsideLocationsTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String, _ text: String = "x") throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func shownSplit(_ locations: OutsideLocations) -> WorkspaceSplitViewController {
        let split = WorkspaceSplitViewController(locations: locations)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = split
        window.isHidden = false
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in window.isHidden = true }
        return split
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }

    func testLocationsAreFoundAgainAfterALaunchAndAMove() async throws {
        let note = try file("note.md")
        let folder = try file("Work/plan.md").deletingLastPathComponent()
        let locations = OutsideLocations(defaults: defaults)
        try locations.add(note)
        try locations.add(folder)
        let reference = try XCTUnwrap(DocumentReference.string(
            for: folder.appendingPathComponent("plan.md"), in: locations
        ))

        let moved = root.appendingPathComponent("renamed.md"), movedFolder = root.appendingPathComponent("Office")
        try FileManager.default.moveItem(at: note, to: moved)
        try FileManager.default.moveItem(at: folder, to: movedFolder)
        let nextLaunch = OutsideLocations(defaults: defaults)
        XCTAssertEqual(nextLaunch.folders.count, 1)
        let found = try await nextLaunch.url(of: XCTUnwrap(nextLaunch.files.first))
        XCTAssertTrue(found.isSameFile(as: moved))
        let plan = await DocumentReference.outsideDocument(reference, in: nextLaunch)
        XCTAssertEqual(plan?.isSameFile(as: movedFolder.appendingPathComponent("plan.md")), true)
        XCTAssertEqual(OutsideLocations(defaults: defaults).folders.first?.url.lastPathComponent, "Office")
    }

    /// The bookmark follows a deleted file into the trash, where new text would be lost.
    func testWhatIsInTheTrashCountsAsMissingUntilItIsBack() async throws {
        let store = MyFilesStore(), place = MyFilesStore.documentsRoot.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let note = place.appendingPathComponent("todo.md")
        try Data("todo".utf8).write(to: note)
        try OutsideLocations(defaults: defaults).add(note)
        let trashed = try store.trash(MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0))
        XCTAssertTrue(trashed.isInTrash)
        let nextLaunch = OutsideLocations(defaults: defaults), location = try XCTUnwrap(nextLaunch.files.first)
        do {
            let found = try await nextLaunch.url(of: location)
            XCTFail("opens \(found.path)")
        } catch {}
        try FileManager.default.moveItem(at: trashed, to: note)
        let found = try await nextLaunch.url(of: location)
        XCTAssertTrue(found.isSameFile(as: note))
    }

    func testADocumentTrashedWhileItIsOpenLeavesTheList() async throws {
        let place = MyFilesStore.documentsRoot.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let note = place.appendingPathComponent("todo.md")
        try Data("todo".utf8).write(to: note)
        let locations = OutsideLocations(defaults: defaults)
        try locations.add(note)
        let split = shownSplit(locations)
        split.openDocument(note)
        let editor = try XCTUnwrap(split.openEditor(for: note))
        editor.loadViewIfNeeded()
        editor.viewWillAppear(false)
        try await waitFor { editor.isDocumentReady }
        let item = MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0)
        let trashed = try await Task.detached { try MyFilesStore().trash(item) }.value
        defer { try? FileManager.default.removeItem(at: trashed) }
        try await waitFor { split.currentOpenDocumentURL == nil }
        XCTAssertTrue(locations.files.isEmpty)
    }

    func testAFileMovedWhileOpenAndEditedThereIsFoundAtTheNextLaunch() async throws {
        let note = try file("Todo.md", "old list")
        let locations = OutsideLocations(defaults: defaults)
        try locations.add(note)
        let split = shownSplit(locations)
        split.openDocument(note)
        let editor = try XCTUnwrap(split.openEditor(for: note))
        editor.loadViewIfNeeded()
        editor.viewWillAppear(false)
        try await waitFor { editor.isDocumentReady }
        let renamed = root.appendingPathComponent("Todo 2026.md")
        try await Task.detached { try MyFilesStore().relocate(note, to: renamed) }.value
        try await waitFor { locations.files.first?.url.isSameFile(as: renamed) == true }
        let appended = try await editor.appendToLiveDocument("more")
        XCTAssertTrue(appended)
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
        let nextLaunch = OutsideLocations(defaults: defaults)
        let found = try await nextLaunch.url(of: XCTUnwrap(nextLaunch.files.first))
        XCTAssertTrue(found.isSameFile(as: renamed))
    }

    func testAFolderRenamedWhileTheAppRunsIsFoundAgain() async throws {
        let folder = try file("Notes/a.md").deletingLastPathComponent()
        let locations = OutsideLocations(defaults: defaults), location = try locations.add(folder)
        _ = try await locations.url(of: location)
        let renamed = root.appendingPathComponent("Journal")
        try FileManager.default.moveItem(at: folder, to: renamed)
        let found = try await locations.url(of: location)
        XCTAssertTrue(found.isSameFile(as: renamed))
        XCTAssertEqual(locations.folders.first?.url.lastPathComponent, "Journal")
    }

    /// One added folder is inside another. The list does not allow the same row twice.
    func testSearchListsADocumentOnceWhenItsFolderWasAddedTwice() async throws {
        let inner = try file("Work/Sub/plan.md").deletingLastPathComponent()
        let locations = OutsideLocations(defaults: defaults)
        try locations.add(inner)
        try locations.add(inner.deletingLastPathComponent())
        for roots in [locations.folders.map(\.url), locations.folders.reversed().map(\.url)] {
            let found = MyFilesSearchEngine().search("plan", in: roots)
            XCTAssertEqual(found.map(\.item.url.lastPathComponent), ["plan.md"])
        }
        let split = shownSplit(locations)
        split.rootBrowser.navigationItem.searchController?.searchBar.text = "plan"
        split.rootBrowser.refreshSearchIfNeeded()
        try await waitFor {
            split.rootBrowser.dataSource.snapshot().itemIdentifiers
                .contains { $0.url.lastPathComponent == "plan.md" && $0.outside == nil }
        }
    }

    /// A window that comes back waits for its own document, even if it takes a while.
    func testARestoredWindowDoesNotShowAnotherDocumentMeanwhile() async throws {
        let previous = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previous }
        let own = try MyFilesStore().createDocument(named: UUID().uuidString, in: MyFilesStore.documentsRoot)
        defer { try? FileManager.default.removeItem(at: own) }
        let outside = try file("Outside.md", "outside")
        try OutsideLocations(defaults: defaults).add(outside)
        let locations = OutsideLocations(defaults: defaults)
        EditorPreferenceStore.lastOpenedDocument = DocumentReference.string(for: own, in: locations)
        let split = WorkspaceSplitViewController(locations: locations)
        XCTAssertTrue(split.openDocument(named: try XCTUnwrap(DocumentReference.string(for: outside, in: locations))))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1133, height: 744))
        window.rootViewController = split
        window.isHidden = false
        defer { window.isHidden = true }
        split.viewDidAppear(false)
        XCTAssertNil(split.openEditor(for: own))
        try await waitFor { split.currentOpenDocumentURL != nil }
        XCTAssertEqual(split.currentOpenDocumentURL?.lastPathComponent, "Outside.md")
        split.closeCurrentDocument()
    }

    func testRecentFilesComeFirstAndOldOnesLeaveWhileFoldersStay() throws {
        let locations = OutsideLocations(defaults: defaults)
        try locations.add(root)
        let files = try (0..<12).map { try file("\($0).md") }
        for url in files { try locations.add(url) }
        try locations.add(files[5])
        XCTAssertEqual(locations.folders.count, 1)
        XCTAssertEqual(locations.files.first?.url, files[5])
        XCTAssertEqual(Set(locations.files.map(\.url)).count, locations.files.count, "a file is listed once")
        XCTAssertFalse(locations.files.contains { $0.url == files[0] })
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[0].path), "leaving the list never touches the file")
    }

    func testAnOutsideDocumentIsEditedWhereItIs() async throws {
        let previous = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previous }
        let note = try file("Travel \(UUID().uuidString).md", "Kyoto")
        let locations = OutsideLocations(defaults: defaults)
        let split = shownSplit(locations)
        let before = MyFilesStore().items(in: MyFilesStore.documentsRoot, sort: .name, ascending: true)
        split.rootBrowser.openExternalURL(note)
        let editor = try XCTUnwrap(split.openEditor(for: note))
        let appended = try await editor.appendToLiveDocument("Nara")
        XCTAssertTrue(appended)
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Kyoto\nNara")
        XCTAssertEqual(
            MyFilesStore().items(in: MyFilesStore.documentsRoot, sort: .name, ascending: true).map(\.url),
            before.map(\.url), "no copy joins My Files"
        )
        split.rootBrowser.reload(animated: false)
        let snapshot = split.rootBrowser.dataSource.snapshot()
        XCTAssertEqual(snapshot.itemIdentifiers(inSection: .outside).map(\.url), [note])

        // Another app renames the open file. Editing goes on in the renamed file.
        let renamed = note.deletingLastPathComponent().appendingPathComponent("Japan.md")
        let mover = Task.detached { try MyFilesStore().relocate(note, to: renamed) }
        try await mover.value
        try await waitFor { split.currentOpenDocumentURL?.isSameFile(as: renamed) == true }
        try await waitFor { editor.navigationItem.title == "Japan" }
        let again = try await editor.appendToLiveDocument("Osaka")
        XCTAssertTrue(again)
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), "Kyoto\nNara\nOsaka")
        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
        XCTAssertEqual(locations.files.first?.url.lastPathComponent, "Japan.md")
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
    }

    func testADocumentDeletedElsewhereClosesAndStaysDeleted() async throws {
        let previous = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previous }
        let note = try file("Old list.md", "milk")
        let locations = OutsideLocations(defaults: defaults)
        let split = shownSplit(locations)
        split.rootBrowser.openExternalURL(note)
        let editor = try XCTUnwrap(split.openEditor(for: note))
        editor.loadViewIfNeeded()
        editor.viewWillAppear(false)
        try await waitFor { editor.controller.source == "milk" }
        let item = MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0)
        try await Task.detached { try MyFilesStore().deletePermanently(item) }.value
        try await waitFor { split.currentOpenDocumentURL == nil }
        try await waitFor { (split.presentedViewController as? UIAlertController)?.title?.contains("Old list") == true }
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
        XCTAssertTrue(locations.all.isEmpty)
    }

    func testUnsavedTextSurvivesADeletionElsewhere() async throws {
        for isAnnounced in [true, false] {
            let note = try file("List.md", "milk")
            let document = MarkdownUIDocument(fileURL: note)
            var closed = false
            document.onDeletion = { _, _ in closed = true }
            let editor = EditorViewController(document: document)
            editor.loadViewIfNeeded()
            editor.viewWillAppear(false)
            try await waitFor { editor.controller.source == "milk" }
            editor.controller.apply(
                replacementRange: NSRange(location: 4, length: 0), replacementString: ", tea",
                selectedAfter: NSRange(location: 9, length: 0)
            )
            let item = MyFilesItem(url: note, isDirectory: false, modifiedDate: .now, size: 0)
            try await Task.detached {
                if isAnnounced { try MyFilesStore().deletePermanently(item) }
                else { try FileManager.default.removeItem(at: note) }
            }.value
            let saved = await withCheckedContinuation { done in
                editor.flushAndCloseDocument { done.resume(returning: $0) }
            }
            XCTAssertTrue(saved)
            XCTAssertFalse(closed)
            XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "milk, tea")
        }
    }

    func testPicturesAskForTheFolderOfASingleFileOnce() async throws {
        let picture = root.appendingPathComponent("map.png")
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).pngData { context in
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        try image.write(to: picture)
        // Outside the simulator the sandbox refuses in the same way.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: picture.path)
        let note = try file("Route.md", "# Route\n\n![Map](map.png)\n\nText")
        let locations = OutsideLocations(defaults: defaults)
        let split = shownSplit(locations)
        split.rootBrowser.openExternalURL(note)
        let editor = try XCTUnwrap(split.openEditor(for: note))
        editor.loadViewIfNeeded()
        editor.view.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        editor.viewWillAppear(false)
        editor.viewDidAppear(false)
        XCTAssertTrue(editor.lacksFolder)
        try await waitFor { editor.view.subviews.contains { $0 is ActionToast } }

        editor.view.subviews.first { $0 is ActionToast }?.removeFromSuperview()
        editor.controller.asyncRenderedImageDidBecomeAvailable()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(editor.view.subviews.contains { $0 is ActionToast }, "it asks once for a document")

        try locations.add(root)
        XCTAssertFalse(editor.lacksFolder, "the folder gives access to everything in it")
        split.closeCurrentDocument()
    }

    func testAnAddedFolderListsItsDocumentsAndKeepsNewOnesThere() async throws {
        let folder = try file("Work/plan.md").deletingLastPathComponent()
        let locations = OutsideLocations(defaults: defaults)
        try locations.add(folder)
        let list = MyFilesViewController(directory: folder, isRoot: false, locations: locations)
        list.loadViewIfNeeded()
        list.viewWillAppear(false)
        try await waitFor { list.dataSource.snapshot().itemIdentifiers.map(\.displayName) == ["plan"] }
        XCTAssertTrue(list.place.url.isSameFile(as: folder), "moving starts at the folder, not in My Files")

        let split = shownSplit(locations)
        split.rootBrowser.navigationItem.searchController?.searchBar.text = "plan"
        split.rootBrowser.refreshSearchIfNeeded()
        try await waitFor {
            split.rootBrowser.dataSource.snapshot().itemIdentifiers.contains {
                $0.url.isSameFile(as: folder.appendingPathComponent("plan.md"))
            }
        }
        XCTAssertEqual(list.outsideItems, [])
    }

    func testACopyMadeForTheAppJoinsMyFiles() throws {
        let name = "Shared \(UUID().uuidString)"
        let note = try file("\(name).md")
        let locations = OutsideLocations(defaults: defaults)
        // The app is launched by the file: no screen exists yet.
        let split = WorkspaceSplitViewController(locations: locations)
        split.rootBrowser.openExternalURL(note, inPlace: false)
        XCTAssertFalse(split.rootBrowser.isViewLoaded)
        let copy = MyFilesStore.documentsRoot.appendingPathComponent("\(name).md")
        defer { try? FileManager.default.removeItem(at: copy) }
        XCTAssertNotNil(split.openEditor(for: copy))
        XCTAssertTrue(locations.all.isEmpty)
        split.closeCurrentDocument()
    }

    func testPlacesAreNamedAsInTheFilesApp() {
        func place(_ path: String) -> String { URL(fileURLWithPath: path).placeDescription }
        let library = "/private/var/mobile/Library/Mobile Documents"
        XCTAssertEqual(place("\(library)/com~apple~CloudDocs/Notes/Trip/day.md"), "iCloud Drive › Notes › Trip")
        XCTAssertEqual(place("\(library)/com~apple~CloudDocs/day.md"), "iCloud Drive")
        XCTAssertEqual(place("\(library)/iCloud~com~example~app/Documents/Drafts/day.md"), "iCloud Drive › Drafts")
        let storage = "/private/var/mobile/Containers/Shared/AppGroup/1/File Provider Storage"
        XCTAssertEqual(place("\(storage)/9/Team/day.md"), "Team")
        XCTAssertEqual(place("\(storage)/day.md"), MyFilesViewController.ownFolderTitle)
    }
}

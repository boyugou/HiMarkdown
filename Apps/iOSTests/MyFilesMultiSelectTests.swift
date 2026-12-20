import XCTest
@testable import HiMarkdowniOS

/// State-level coverage for My Files' multi-select batch delete/move: not
/// full UI-interaction tests (the collection view needs a real window to lay
/// out selectable cells), but the surrounding state machine — entering/
/// leaving selecting mode, and the batch operations themselves against the
/// store — that a UI-level test would otherwise have to re-derive.
@MainActor
final class MyFilesMultiSelectTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testNotSelectingByDefault() {
        let browser = MyFilesViewController(directory: root)
        browser.loadViewIfNeeded()
        XCTAssertFalse(browser.isSelecting)
        XCTAssertTrue(browser.selectedItems.isEmpty)
    }

    func testMoveDestinationPickerAcceptsMultipleItems() throws {
        let store = MyFilesStore()
        let first = try store.createDocument(named: "first", in: root)
        let second = try store.createDocument(named: "second", in: root)
        let destination = try store.createFolder(named: "Dest", in: root)

        var movedTo: URL?
        let picker = MoveDestinationPicker(
            items: [
                MyFilesItem(url: first, isDirectory: false, modifiedDate: .now, size: 0),
                MyFilesItem(url: second, isDirectory: false, modifiedDate: .now, size: 0)
            ],
            directory: destination,
            store: store,
            onMove: { movedTo = $0 }
        )
        picker.loadViewIfNeeded()
        // "Move Here" is enabled for a destination that is neither item's
        // existing parent nor (for a folder among the items) itself/a
        // descendant of it.
        XCTAssertEqual(picker.navigationItem.rightBarButtonItem?.isEnabled, true)
    }

    func testMoveDestinationPickerDisablesTheSharedParentAsADestination() throws {
        let store = MyFilesStore()
        let first = try store.createDocument(named: "first", in: root)
        let second = try store.createDocument(named: "second", in: root)

        let picker = MoveDestinationPicker(
            items: [
                MyFilesItem(url: first, isDirectory: false, modifiedDate: .now, size: 0),
                MyFilesItem(url: second, isDirectory: false, modifiedDate: .now, size: 0)
            ],
            directory: root,
            store: store,
            onMove: { _ in }
        )
        picker.loadViewIfNeeded()
        XCTAssertEqual(
            picker.navigationItem.rightBarButtonItem?.isEnabled,
            false,
            "moving into the items' own current folder is a no-op"
        )
    }

    func testSuccessfulMoveExitsSelectionAndRemovesBatchActions() async throws {
        let store = MyFilesStore()
        let note = try store.createDocument(named: "Trip", in: root)
        let destination = try store.createFolder(named: "Destination", in: root)
        let browser = MyFilesViewController(directory: root)
        browser.loadViewIfNeeded()
        browser.view.frame = CGRect(x: 0, y: 0, width: 390, height: 650)
        browser.reload(animated: false)
        browser.view.layoutIfNeeded()
        browser.beginSelecting()
        let item = try XCTUnwrap(browser.dataSource.snapshot().itemIdentifiers.first { $0.url == note })
        let path = try XCTUnwrap(browser.dataSource.indexPath(for: item))
        browser.collectionView.selectItem(at: path, animated: false, scrollPosition: [])
        browser.selectionDidChange()
        let toolbar = try XCTUnwrap(browser.selectionToolbar)
        XCTAssertEqual(toolbar.items?.first?.isEnabled, true)
        XCTAssertEqual(toolbar.items?.last?.isEnabled, true)

        browser.moveItems(browser.selectedItems, into: destination)

        XCTAssertEqual(toolbar.items?.first?.isEnabled, false)
        XCTAssertEqual(toolbar.items?.last?.isEnabled, false)
        let deadline = ContinuousClock.now + .seconds(2)
        while browser.isMovingItems, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(browser.isSelecting)
        XCTAssertTrue(browser.selectedItems.isEmpty)
        XCTAssertNil(browser.selectionToolbar)
        XCTAssertFalse(FileManager.default.fileExists(atPath: note.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Trip.md").path))
    }

    func testBatchStageForDeletionAndRestoreRoundTrips() throws {
        let store = MyFilesStore()
        let first = try store.createDocument(named: "first", in: root)
        let second = try store.createDocument(named: "second", in: root)
        let items = [
            MyFilesItem(url: first, isDirectory: false, modifiedDate: .now, size: 0),
            MyFilesItem(url: second, isDirectory: false, modifiedDate: .now, size: 0)
        ]

        let staged = try items.map { try store.stageForDeletion($0) }
        for item in items {
            XCTAssertFalse(FileManager.default.fileExists(atPath: item.url.path))
        }

        for (item, stagedURL) in zip(items, staged) {
            try store.restoreFromStaging(stagedURL, to: item.url)
        }
        for item in items {
            XCTAssertTrue(FileManager.default.fileExists(atPath: item.url.path), "restore should bring every item back")
        }
    }
}

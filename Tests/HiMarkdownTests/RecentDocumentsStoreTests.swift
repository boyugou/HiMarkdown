import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RecentDocumentsStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "RecentDocumentsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeStore(
        fileExists: @escaping (String) -> Bool = { _ in true },
        notificationCenter: NotificationCenter = NotificationCenter()
    ) -> RecentDocumentsStore {
        RecentDocumentsStore(
            userDefaults: defaults,
            fileExists: fileExists,
            notificationCenter: notificationCenter
        )
    }

    func testFolderRankingUsesHistoryWithoutAccessingFilesOnOtherVolumes() {
        let store = RecentDocumentsStore(userDefaults: defaults, fileExists: { _ in
            XCTFail("Showing a folder should not probe files in another location")
            return false
        })
        let paths = ["/Volumes/Drive/Budget.md", "/Volumes/Other/Archive.md"]
        paths.reversed().forEach { store.recordResolvedPath($0) }
        XCTAssertEqual(store.pathsForRanking, paths)
    }

    func testRecordedURLAppearsFirst() {
        let store = makeStore()
        let url = URL(fileURLWithPath: "/tmp/a.md")
        store.record(url)
        XCTAssertEqual(store.urls.map(\.path), ["/tmp/a.md"])
    }

    func testRecordingSameURLTwiceKeepsSingleEntry() {
        let store = makeStore()
        let url = URL(fileURLWithPath: "/tmp/a.md")
        store.record(url)
        store.record(url)
        XCTAssertEqual(store.urls.count, 1)
    }

    func testRecordingPromotesExistingEntryToFront() {
        let store = makeStore()
        store.record(URL(fileURLWithPath: "/tmp/a.md"))
        store.record(URL(fileURLWithPath: "/tmp/b.md"))
        store.record(URL(fileURLWithPath: "/tmp/a.md"))
        XCTAssertEqual(store.urls.map(\.path), ["/tmp/a.md", "/tmp/b.md"])
    }

    func testLateBackgroundOpenDoesNotBecomeTheNextLaunchDocument() {
        let store = makeStore()
        store.recordResolvedPath("/tmp/active.md")
        store.recordResolvedPath("/tmp/slow.md", promote: false)
        store.recordResolvedPath("/tmp/slow.md", promote: false)

        XCTAssertEqual(store.urls.map(\.path), ["/tmp/active.md", "/tmp/slow.md"])
    }

    func testCapsAtTenEntriesKeepingMostRecent() {
        let store = makeStore()
        for index in 0..<12 {
            store.record(URL(fileURLWithPath: "/tmp/file\(index).md"))
        }
        let paths = store.urls.map(\.path)
        XCTAssertEqual(paths.count, 10)
        XCTAssertEqual(paths.first, "/tmp/file11.md")
        XCTAssertEqual(paths.last, "/tmp/file2.md")
        XCTAssertFalse(paths.contains("/tmp/file0.md"))
        XCTAssertFalse(paths.contains("/tmp/file1.md"))
    }

    func testClearEmptiesTheList() {
        let store = makeStore()
        store.record(URL(fileURLWithPath: "/tmp/a.md"))
        store.record(URL(fileURLWithPath: "/tmp/b.md"))
        XCTAssertTrue(store.hasStoredEntries)

        store.clear()

        XCTAssertTrue(store.urls.isEmpty)
        XCTAssertFalse(store.hasStoredEntries)
    }

    func testRecordPostsDidChangeNotification() {
        let center = NotificationCenter()
        let store = makeStore(notificationCenter: center)
        let expectation = expectation(
            forNotification: RecentDocumentsStore.didChangeNotification,
            object: store,
            notificationCenter: center
        )
        store.record(URL(fileURLWithPath: "/tmp/a.md"))
        wait(for: [expectation], timeout: 10)
    }

    func testClearPostsDidChangeNotification() {
        let center = NotificationCenter()
        let store = makeStore(notificationCenter: center)
        let expectation = expectation(
            forNotification: RecentDocumentsStore.didChangeNotification,
            object: store,
            notificationCenter: center
        )
        store.clear()
        wait(for: [expectation], timeout: 10)
    }

    func testRecordPostsDidChangeNotificationOnMainThreadWhenCalledFromBackground() {
        let center = NotificationCenter()
        let store = makeStore(notificationCenter: center)
        let notificationExpectation = expectation(description: "Recent documents notification")
        let observer = center.addObserver(
            forName: RecentDocumentsStore.didChangeNotification,
            object: store,
            queue: nil
        ) { _ in
            XCTAssertTrue(Thread.isMainThread)
            notificationExpectation.fulfill()
        }
        defer { center.removeObserver(observer) }

        DispatchQueue.global(qos: .userInitiated).async {
            store.record(URL(fileURLWithPath: "/tmp/background.md"))
        }

        wait(for: [notificationExpectation], timeout: 10)
    }

    func testNonExistentFilesAreFilteredFromReads() {
        let existing = "/tmp/exists.md"
        let store = makeStore(fileExists: { $0 == existing })
        store.record(URL(fileURLWithPath: "/tmp/missing.md"))
        store.record(URL(fileURLWithPath: existing))
        XCTAssertEqual(store.urls.map(\.path), [existing])
    }

    func testHiddenMissingFilesStillCountAsClearableHistory() {
        let store = makeStore(fileExists: { _ in false })

        store.record(URL(fileURLWithPath: "/tmp/missing.md"))

        XCTAssertTrue(store.urls.isEmpty)
        XCTAssertTrue(store.hasStoredEntries)
    }
}

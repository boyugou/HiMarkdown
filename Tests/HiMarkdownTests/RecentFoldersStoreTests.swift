import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RecentFoldersStoreTests: XCTestCase {
    private func makeStore(existing: Set<String> = []) -> RecentFoldersStore {
        let defaults = UserDefaults(suiteName: "RecentFoldersStoreTests-\(UUID().uuidString)")!
        return RecentFoldersStore(
            userDefaults: defaults,
            folderExists: { _ in true }, // treat all as present unless overridden
            notificationCenter: NotificationCenter()
        )
    }

    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    func testRecordPromotesAndDedupesMostRecentFirst() {
        let store = makeStore()
        store.record(url("/a")); store.record(url("/b")); store.record(url("/a"))
        XCTAssertEqual(store.folders.map(\.path), ["/a", "/b"])
    }

    func testRecentsAreCappedButPinnedSurvive() {
        let store = makeStore()
        for i in 0..<15 { store.record(url("/f\(i)")) }
        XCTAssertEqual(store.folders.count, RecentFoldersStore.maxEntries)
        // Pin one that would otherwise be evicted, then push it out of recents.
        store.togglePin(url("/f0"))
        for i in 15..<30 { store.record(url("/f\(i)")) }
        XCTAssertTrue(store.folders.map(\.path).contains("/f0"), "pinned folder must survive the cap")
    }

    func testPinnedSortFirstInPinOrder() {
        let store = makeStore()
        store.record(url("/a")); store.record(url("/b")); store.record(url("/c"))
        store.togglePin(url("/c"))
        store.togglePin(url("/a"))
        let paths = store.folders.map(\.path)
        XCTAssertEqual(Array(paths.prefix(2)), ["/c", "/a"], "pinned appear first in pin order")
        XCTAssertEqual(paths.last, "/b")
    }

    func testTogglePinIsReversibleAndReflectedByIsPinned() {
        let store = makeStore()
        store.record(url("/a"))
        XCTAssertFalse(store.isPinned(url("/a")))
        store.togglePin(url("/a"))
        XCTAssertTrue(store.isPinned(url("/a")))
        store.togglePin(url("/a"))
        XCTAssertFalse(store.isPinned(url("/a")))
    }

    func testMissingFoldersAreFilteredOnRead() {
        let defaults = UserDefaults(suiteName: "RecentFoldersStoreTests-\(UUID().uuidString)")!
        let store = RecentFoldersStore(
            userDefaults: defaults,
            folderExists: { $0 == "/keep" },
            notificationCenter: NotificationCenter()
        )
        store.record(url("/gone")); store.record(url("/keep"))
        XCTAssertEqual(store.folders.map(\.path), ["/keep"])
    }
}

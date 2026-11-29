import XCTest
@testable import MarkdownRender

final class LRUCacheTests: XCTestCase {
    func testReturnsNilForAMissingKey() {
        let cache = LRUCache<String, Int>(capacity: 2)
        XCTAssertNil(cache.value(forKey: "a"))
    }

    func testReturnsTheInsertedValue() {
        let cache = LRUCache<String, Int>(capacity: 2)
        cache.insert(1, forKey: "a")
        XCTAssertEqual(cache.value(forKey: "a"), 1)
    }

    func testInsertingPastCapacityEvictsTheLeastRecentlyUsedKey() {
        let cache = LRUCache<String, Int>(capacity: 2)
        cache.insert(1, forKey: "a")
        cache.insert(2, forKey: "b")
        cache.insert(3, forKey: "c")

        XCTAssertNil(cache.value(forKey: "a"), "least recently used entry should be evicted")
        XCTAssertEqual(cache.value(forKey: "b"), 2)
        XCTAssertEqual(cache.value(forKey: "c"), 3)
    }

    func testReadingAnEntryProtectsItFromEviction() {
        let cache = LRUCache<String, Int>(capacity: 2)
        cache.insert(1, forKey: "a")
        cache.insert(2, forKey: "b")
        _ = cache.value(forKey: "a") // "a" is now more recently used than "b"
        cache.insert(3, forKey: "c")

        XCTAssertNil(cache.value(forKey: "b"), "least recently used entry (b, not a) should be evicted")
        XCTAssertEqual(cache.value(forKey: "a"), 1)
        XCTAssertEqual(cache.value(forKey: "c"), 3)
    }

    func testReinsertingAnExistingKeyUpdatesItsValueAndRecency() {
        let cache = LRUCache<String, Int>(capacity: 2)
        cache.insert(1, forKey: "a")
        cache.insert(2, forKey: "b")
        cache.insert(10, forKey: "a") // refreshes "a"'s recency and its value
        cache.insert(3, forKey: "c")

        XCTAssertNil(cache.value(forKey: "b"), "least recently used entry (b) should be evicted")
        XCTAssertEqual(cache.value(forKey: "a"), 10, "re-inserting updates the stored value")
    }

    func testRemoveAllDropsEveryEntry() {
        let cache = LRUCache<String, Int>(capacity: 2)
        cache.insert(1, forKey: "a")
        cache.insert(2, forKey: "b")
        cache.removeAll()

        XCTAssertNil(cache.value(forKey: "a"))
        XCTAssertNil(cache.value(forKey: "b"))
    }

    func testCapacityOfLessThanOneIsClampedToOne() {
        let cache = LRUCache<String, Int>(capacity: 0)
        cache.insert(1, forKey: "a")
        cache.insert(2, forKey: "b")

        XCTAssertNil(cache.value(forKey: "a"))
        XCTAssertEqual(cache.value(forKey: "b"), 2)
    }
}

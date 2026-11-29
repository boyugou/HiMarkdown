import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class AsyncRenderedImageObserverRegistryTests: XCTestCase {
    private final class CountingObserver: AsyncRenderedImageObserver {
        private(set) var count = 0
        func asyncRenderedImageDidBecomeAvailable() { count += 1 }
    }

    func testNotifiesEveryRegisteredObserver() {
        let registry = AsyncRenderedImageObserverRegistry()
        let first = CountingObserver()
        let second = CountingObserver()
        registry.add(first)
        registry.add(second)

        registry.notifyImageDidBecomeAvailable()

        // The fix: completion fans out to all live observers (one per window),
        // not just the most recently registered one.
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.count, 1)
    }

    func testReleasedObserverIsDroppedAndNoLongerNotified() {
        let registry = AsyncRenderedImageObserverRegistry()
        let survivor = CountingObserver()
        registry.add(survivor)
        do {
            let transient = CountingObserver()
            registry.add(transient)
        } // transient is released here; the weak registry must drop it.

        registry.notifyImageDidBecomeAvailable()

        XCTAssertEqual(survivor.count, 1)
    }

    func testRemovedObserverIsNoLongerNotified() {
        let registry = AsyncRenderedImageObserverRegistry()
        let observer = CountingObserver()
        registry.add(observer)
        registry.remove(observer)

        registry.notifyImageDidBecomeAvailable()

        XCTAssertEqual(observer.count, 0)
    }
}

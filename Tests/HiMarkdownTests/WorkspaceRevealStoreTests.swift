import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceRevealStoreTests: XCTestCase {
    func testConsumeReturnsRequestedRangeOnce() {
        let store = WorkspaceRevealStore()
        let url = URL(fileURLWithPath: "/w/note.md")
        store.request(NSRange(location: 12, length: 4), for: url)
        XCTAssertEqual(store.consume(for: url), NSRange(location: 12, length: 4))
        XCTAssertNil(store.consume(for: url), "the reveal is one-shot")
    }

    func testConsumeNilForUnknownURL() {
        let store = WorkspaceRevealStore()
        XCTAssertNil(store.consume(for: URL(fileURLWithPath: "/w/none.md")))
        XCTAssertNil(store.consume(for: nil))
    }

    func testLatestRequestWins() {
        let store = WorkspaceRevealStore()
        let url = URL(fileURLWithPath: "/w/note.md")
        store.request(NSRange(location: 1, length: 1), for: url)
        store.request(NSRange(location: 9, length: 2), for: url)
        XCTAssertEqual(store.consume(for: url), NSRange(location: 9, length: 2))
    }

    func testKeysAreIndependentPerPath() {
        let store = WorkspaceRevealStore()
        let a = URL(fileURLWithPath: "/w/a.md")
        let b = URL(fileURLWithPath: "/w/b.md")
        store.request(NSRange(location: 3, length: 1), for: a)
        XCTAssertNil(store.consume(for: b))
        XCTAssertEqual(store.consume(for: a), NSRange(location: 3, length: 1))
    }
}

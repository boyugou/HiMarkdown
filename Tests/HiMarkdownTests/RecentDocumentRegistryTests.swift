import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class RecentDocumentRegistryTests: XCTestCase {
    func testRememberRegistersURLWithNativeRecentDocuments() {
        var rememberedURL: URL?
        let registry = RecentDocumentRegistry(
            noteRecentDocumentURL: { rememberedURL = $0 },
            clearRecentDocuments: {}
        )
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Notes.md")

        registry.remember(url)

        XCTAssertEqual(rememberedURL, url)
    }

    func testClearClearsNativeRecentDocuments() {
        var didClear = false
        let registry = RecentDocumentRegistry(
            noteRecentDocumentURL: { _ in },
            clearRecentDocuments: { didClear = true }
        )

        registry.clear()

        XCTAssertTrue(didClear)
    }
}

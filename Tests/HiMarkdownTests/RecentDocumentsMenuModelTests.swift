import Combine
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class RecentDocumentsMenuModelTests: XCTestCase {
    func testMenuModelExposesNativeEmptyStateAndClearAvailability() {
        let store = makeIsolatedStore(fileExists: { _ in false })
        let model = RecentDocumentsMenuModel(store: store)

        XCTAssertTrue(model.isEmpty)
        XCTAssertFalse(model.canClear)
        XCTAssertEqual(RecentDocumentsMenuModel.emptyStateTitle, "No Recent Documents")
        XCTAssertEqual(
            RecentDocumentsMenuModel.emptyStateHelpText,
            "There are no recent Markdown documents to open."
        )
        XCTAssertEqual(RecentDocumentsMenuModel.clearTitle, "Clear Menu")
        XCTAssertEqual(RecentDocumentsMenuModel.clearHelpText, "Clear the recent document history.")
    }

    func testMenuModelAllowsClearingHiddenStaleHistory() async {
        let store = makeIsolatedStore(fileExists: { _ in false })

        store.record(URL(fileURLWithPath: "/tmp/missing.md"))
        let model = RecentDocumentsMenuModel(store: store)
        let validated = expectation(description: "The unavailable file has been filtered")
        let observation = model.$urls.dropFirst().sink { urls in
            XCTAssertEqual(urls, [])
            validated.fulfill()
        }
        defer { observation.cancel() }

        await fulfillment(of: [validated], timeout: 10)
        XCTAssertTrue(model.isEmpty)
        XCTAssertTrue(model.canClear)
    }

    func testMenuCanLoadWhileTheFileExistenceProbeIsStillPending() async {
        let started = expectation(description: "Background probe started")
        let release = DispatchSemaphore(value: 0)
        let url = URL(fileURLWithPath: "/tmp/Recent.md")
        let store = makeIsolatedStore { _ in
            XCTAssertFalse(Thread.isMainThread)
            started.fulfill()
            if !Thread.isMainThread { _ = release.wait(timeout: .now() + 5) }
            return true
        }
        store.record(url)
        let model = RecentDocumentsMenuModel(store: store)
        let loaded = expectation(description: "The recent row became available")
        let observation = model.$urls.dropFirst().sink { urls in
            XCTAssertEqual(urls, [url.resolvingSymlinksInPath()])
            loaded.fulfill()
        }
        defer { observation.cancel() }

        await fulfillment(of: [started], timeout: 10)
        XCTAssertTrue(model.canClear)
        XCTAssertTrue(model.isEmpty)
        release.signal()
        await fulfillment(of: [loaded], timeout: 10)
        XCTAssertFalse(model.isEmpty)
    }

    func testMenuItemsUseFileNameForUniqueRecentDocuments() {
        let items = RecentDocumentsMenuItem.makeItems(for: [
            URL(fileURLWithPath: "/Users/alex/Documents/Notes.md"),
            URL(fileURLWithPath: "/Users/alex/Documents/Draft.md")
        ])

        XCTAssertEqual(items.map(\.title), ["Notes.md", "Draft.md"])
    }

    func testMenuItemsExposeNativeHelpAndAccessibilityLabels() {
        let item = RecentDocumentsMenuItem.makeItems(for: [
            URL(fileURLWithPath: "/Users/alex/Documents/Writing/Notes.md")
        ])[0]

        XCTAssertEqual(item.helpText, "Open /Users/alex/Documents/Writing/Notes.md")
        XCTAssertEqual(item.accessibilityLabel, "Open recent document Notes.md from Writing")
    }

    func testMenuItemsDisambiguateDuplicateFileNamesWithParentFolder() {
        let items = RecentDocumentsMenuItem.makeItems(for: [
            URL(fileURLWithPath: "/Users/alex/ProjectA/README.md"),
            URL(fileURLWithPath: "/Users/alex/ProjectB/README.md"),
            URL(fileURLWithPath: "/Users/alex/Notes/Ideas.md")
        ])

        XCTAssertEqual(items.map(\.title), [
            "README.md (ProjectA)",
            "README.md (ProjectB)",
            "Ideas.md"
        ])
    }

    func testMenuItemsUseEnoughPathContextWhenDuplicateFileNamesShareParentFolder() {
        let items = RecentDocumentsMenuItem.makeItems(for: [
            URL(fileURLWithPath: "/Users/alex/ClientA/Project/README.md"),
            URL(fileURLWithPath: "/Users/alex/ClientB/Project/README.md")
        ])

        XCTAssertEqual(items.map(\.title), [
            "README.md (ClientA/Project)",
            "README.md (ClientB/Project)"
        ])
    }

    private func makeIsolatedStore(fileExists: @escaping (String) -> Bool) -> RecentDocumentsStore {
        let suiteName = "RecentDocumentsMenuModelTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return RecentDocumentsStore(userDefaults: defaults, fileExists: fileExists)
    }
}

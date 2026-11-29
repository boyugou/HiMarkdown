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

    func testMenuModelAllowsClearingHiddenStaleHistory() {
        let store = makeIsolatedStore(fileExists: { _ in false })

        store.record(URL(fileURLWithPath: "/tmp/missing.md"))
        let model = RecentDocumentsMenuModel(store: store)

        XCTAssertTrue(model.isEmpty)
        XCTAssertTrue(model.canClear)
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

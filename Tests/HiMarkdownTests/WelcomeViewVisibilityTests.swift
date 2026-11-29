import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WelcomeViewVisibilityTests: XCTestCase {
    func testShowsWelcomeForEmptySentinelDocument() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertTrue(WelcomeViewVisibility.shouldShowWelcome(for: document))
    }

    func testHidesWelcomeWhenDocumentHasText() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "hello",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertFalse(WelcomeViewVisibility.shouldShowWelcome(for: document))
    }

    func testHidesWelcomeWhenDocumentHasFileURL() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "",
            fileURL: url,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertFalse(WelcomeViewVisibility.shouldShowWelcome(for: document))
    }

    func testHidesWelcomeWhenSavedTextMatchesNonEmptyText() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "draft",
            fileURL: nil,
            savedText: "draft",
            loadedFileModificationDate: nil
        )

        XCTAssertFalse(WelcomeViewVisibility.shouldShowWelcome(for: document))
    }
}

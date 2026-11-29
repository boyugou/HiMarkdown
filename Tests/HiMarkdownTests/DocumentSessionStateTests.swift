import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentSessionStateTests: XCTestCase {
    func testInitialEmptyDocumentShowsWelcome() {
        let state = DocumentSessionState()

        XCTAssertTrue(state.shouldShowWelcome(for: .empty))
    }

    func testNewDocumentHidesWelcomeEvenWhenDocumentIsEmptySentinel() {
        var state = DocumentSessionState()

        state.markEnteredEditor()

        XCTAssertFalse(state.shouldShowWelcome(for: .empty))
    }

    func testLoadedDocumentHidesWelcomeAndRecordsEditorEntry() {
        var state = DocumentSessionState()
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "",
            fileURL: URL(fileURLWithPath: "/tmp/Notes.md"),
            savedText: "",
            loadedFileModificationDate: .distantPast
        )

        state.markEnteredEditor()

        XCTAssertFalse(state.shouldShowWelcome(for: document))
        XCTAssertTrue(state.hasEnteredEditor)
    }

    func testNonEmptyDraftHidesWelcomeEvenBeforeExplicitEditorEntry() {
        let state = DocumentSessionState()
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "Draft",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertFalse(state.shouldShowWelcome(for: document))
    }
}

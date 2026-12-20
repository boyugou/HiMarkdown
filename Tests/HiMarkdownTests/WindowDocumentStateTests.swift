import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class WindowDocumentStateTests: XCTestCase {
    func testUsesDocumentURLAsWindowRepresentedURL() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Notes\n",
            fileURL: url,
            savedText: "# Notes\n",
            loadedFileModificationDate: nil
        )

        let state = WindowDocumentState(document: document)

        XCTAssertEqual(state.title, "Notes.md")
        XCTAssertEqual(state.representedURL, url)
        XCTAssertFalse(state.isDocumentEdited)
    }

    func testMarksWindowEditedWhenDocumentHasUnsavedChanges() {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\nUnsaved\n",
            fileURL: nil,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil
        )

        let state = WindowDocumentState(document: document)

        XCTAssertEqual(state.title, "Draft.md")
        XCTAssertNil(state.representedURL)
        XCTAssertTrue(state.isDocumentEdited)
    }

    func testAutosavedUntitledDocumentDoesNotUseInternalRepresentedURLAndStaysEdited() {
        let autosaveURL =
            URL(fileURLWithPath: "/Users/alex/Library/Application Support/HiMarkdown/Autosave/Untitled.md")
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: autosaveURL,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        let state = WindowDocumentState(document: document)

        XCTAssertEqual(state.title, "Untitled.md")
        XCTAssertNil(state.representedURL)
        XCTAssertTrue(state.isDocumentEdited)
    }
}

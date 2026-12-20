import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorDocumentLocationPolicyTests: XCTestCase {
    func testFileBackedDocumentExposesURLToEditor() {
        let fileURL = URL(fileURLWithPath: "/Users/alex/Notes/Research.md")
        let document = MarkdownDocument(
            displayName: "Research.md",
            text: "# Research",
            fileURL: fileURL,
            savedText: "# Research",
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(EditorDocumentLocationPolicy.documentURL(for: document), fileURL)
    }

    func testUnsavedDocumentHasNoEditorDocumentURL() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft",
            fileURL: nil,
            savedText: "# Draft",
            loadedFileModificationDate: nil
        )

        XCTAssertNil(EditorDocumentLocationPolicy.documentURL(for: document))
    }

    func testAutosavedUntitledDocumentHidesInternalAutosaveURLFromEditor() {
        let autosaveURL =
            URL(fileURLWithPath: "/Users/alex/Library/Application Support/HiMarkdown/Autosave/Untitled.md")
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft",
            fileURL: autosaveURL,
            savedText: "# Draft",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        XCTAssertNil(EditorDocumentLocationPolicy.documentURL(for: document))
    }
}

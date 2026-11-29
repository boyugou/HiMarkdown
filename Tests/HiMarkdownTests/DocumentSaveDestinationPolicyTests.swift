import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentSaveDestinationPolicyTests: XCTestCase {
    func testUntitledDocumentSavesAs() {
        let document = MarkdownDocument.empty

        let destination = DocumentSaveDestinationPolicy().destination(for: document)

        XCTAssertEqual(destination, .saveAs)
    }

    func testFileBackedDocumentSavesToExistingURL() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Notes\n",
            fileURL: url,
            savedText: "# Notes\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 1)
        )

        let destination = DocumentSaveDestinationPolicy().destination(for: document)

        XCTAssertEqual(destination, .save(url))
    }

    func testAutosavedUntitledDocumentSavesAsInsteadOfInternalAutosaveURL() {
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdown-Autosave/Untitled.md")
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: autosaveURL,
            savedText: "# Draft\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 1),
            isAutosavedUntitled: true
        )

        let destination = DocumentSaveDestinationPolicy().destination(for: document)

        XCTAssertEqual(destination, .saveAs)
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentSaveAsControllerTests: XCTestCase {
    func testSaveAsResolvesSelectedURLBeforeSaving() {
        let selectedURL = URL(fileURLWithPath: "/tmp/Draft")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Draft.md")
        let controller = DocumentSaveAsController(saveDocument: { document, destinationURL in
            XCTAssertEqual(destinationURL, resolvedURL)
            document.fileURL = destinationURL
            document.displayName = destinationURL.lastPathComponent
            document.savedText = document.text
            document.loadedFileModificationDate = Date(timeIntervalSince1970: 1)
        })
        var document = dirtyUntitledDocument()

        let result = controller.saveAs(&document, selectedURL: selectedURL)

        XCTAssertTrue(result.didSave)
        XCTAssertNil(result.alert)
        XCTAssertEqual(document.fileURL, resolvedURL)
        XCTAssertEqual(document.displayName, "Draft.md")
        XCTAssertFalse(document.isDirty)
    }

    func testSaveAsFailureLeavesDocumentDirtyAndReturnsAlertForResolvedURL() {
        let selectedURL = URL(fileURLWithPath: "/tmp/Denied")
        let controller = DocumentSaveAsController(saveDocument: { _, _ in
            throw CocoaError(.fileWriteNoPermission)
        })
        var document = dirtyUntitledDocument()

        let result = controller.saveAs(&document, selectedURL: selectedURL)

        XCTAssertFalse(result.didSave)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Could not save Denied.md:") == true)
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.displayName, "Untitled")
        XCTAssertTrue(document.isDirty)
    }

    private func dirtyUntitledDocument() -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Untitled",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
    }
}

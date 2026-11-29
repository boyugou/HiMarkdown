import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentSaveControllerTests: XCTestCase {
    func testSuccessfulSaveUpdatesDocumentAndReturnsNoAlert() {
        let url = URL(fileURLWithPath: "/tmp/Saved.md")
        let controller = DocumentSaveController(saveDocument: { document, destinationURL in
            XCTAssertEqual(destinationURL, url)
            document.fileURL = destinationURL
            document.displayName = destinationURL.lastPathComponent
            document.savedText = document.text
            document.loadedFileModificationDate = Date(timeIntervalSince1970: 1)
        })
        var document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Saved\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let result = controller.save(&document, to: url)

        XCTAssertTrue(result.didSave)
        XCTAssertNil(result.alert)
        XCTAssertEqual(document.displayName, "Saved.md")
        XCTAssertFalse(document.isDirty)
        XCTAssertNotNil(document.loadedFileModificationDate)
    }

    func testExternalModificationProducesSpecificConflictAlert() {
        let url = URL(fileURLWithPath: "/tmp/Conflict.md")
        let controller = DocumentSaveController(saveDocument: { _, _ in
            throw MarkdownFileService.FileError.externalModificationDetected
        })
        var document = MarkdownDocument(
            displayName: "Conflict.md",
            text: "# Local\n",
            fileURL: url,
            savedText: "# Saved\n",
            loadedFileModificationDate: .distantPast
        )

        let result = controller.save(&document, to: url)

        XCTAssertFalse(result.didSave)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertEqual(
            result.alert?.message,
            "Conflict.md changed on disk after you opened it. Hi Markdown did not overwrite the external changes. Use Save As to keep your local edits in a new file, or choose Revert to Saved to reload the disk version."
        )
        XCTAssertTrue(result.alert?.message.contains("Save As") == true)
        XCTAssertTrue(result.alert?.message.contains("Revert to Saved") == true)
        XCTAssertTrue(document.isDirty)
    }

    func testExternalDeletionProducesSpecificConflictAlert() {
        let url = URL(fileURLWithPath: "/tmp/Deleted.md")
        let controller = DocumentSaveController(saveDocument: { _, _ in
            throw MarkdownFileService.FileError.externalDeletionDetected
        })
        var document = MarkdownDocument(
            displayName: "Deleted.md",
            text: "# Local\n",
            fileURL: url,
            savedText: "# Saved\n",
            loadedFileModificationDate: .distantPast
        )

        let result = controller.save(&document, to: url)

        XCTAssertFalse(result.didSave)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertEqual(
            result.alert?.message,
            "Deleted.md was deleted on disk after you opened it. Hi Markdown did not recreate or overwrite that path. Use Save As to keep your local edits in a new Markdown file, or choose Revert to Saved to discard the local edits."
        )
        XCTAssertTrue(document.isDirty)
    }

    func testGenericSaveFailureProducesDocumentAlert() {
        let url = URL(fileURLWithPath: "/tmp/Denied.md")
        let controller = DocumentSaveController(saveDocument: { _, _ in
            throw CocoaError(.fileWriteNoPermission)
        })
        var document = MarkdownDocument(
            displayName: "Denied.md",
            text: "# Local\n",
            fileURL: url,
            savedText: "# Saved\n",
            loadedFileModificationDate: .distantPast
        )

        let result = controller.save(&document, to: url)

        XCTAssertFalse(result.didSave)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Could not save Denied.md:") == true)
        XCTAssertTrue(document.isDirty)
    }
}

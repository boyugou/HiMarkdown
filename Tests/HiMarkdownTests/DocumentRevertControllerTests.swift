import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentRevertControllerTests: XCTestCase {
    func testRevertsUnsavedDocumentToSavedText() throws {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\nUnsaved\n",
            fileURL: nil,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil
        )
        let controller = DocumentRevertController(loadDocument: { _ in
            XCTFail("Unsaved documents should not load from disk.")
            throw CocoaError(.fileReadNoSuchFile)
        })

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(reverted.text, "# Draft\n")
        XCTAssertEqual(reverted.savedText, "# Draft\n")
        XCTAssertFalse(reverted.isDirty)
        XCTAssertNil(reverted.fileURL)
    }

    func testDirtyDocumentRequiresConfirmationBeforeReverting() throws {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\nUnsaved\n",
            fileURL: nil,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil
        )
        var promptedDocument: MarkdownDocument?
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Unsaved documents should not load from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            confirmRevert: { document in
                promptedDocument = document
                return true
            }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(promptedDocument?.displayName, "Draft.md")
        XCTAssertEqual(reverted.text, "# Draft\n")
    }

    func testCancelingDirtyDocumentRevertLeavesDocumentUnchanged() throws {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\nUnsaved\n",
            fileURL: nil,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil
        )
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Unsaved documents should not load from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            confirmRevert: { _ in false }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(reverted, document)
        XCTAssertTrue(reverted.isDirty)
    }

    func testCleanDocumentRevertDoesNotPromptForConfirmation() throws {
        let document = MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )
        var didPrompt = false
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Unsaved documents should not load from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            confirmRevert: { _ in
                didPrompt = true
                return false
            }
        )

        _ = try controller.revertedDocument(from: document)

        XCTAssertFalse(didPrompt)
    }

    func testRevertsFileBackedDocumentByReloadingFromDisk() throws {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let document = fileBackedDocument(url: url, displayName: "Notes.md", text: "# Local edit\n")
        let loaded = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Disk version\n",
            fileURL: url,
            savedText: "# Disk version\n",
            loadedFileModificationDate: Date()
        )
        let controller = DocumentRevertController(
            loadDocument: { requestedURL in
                XCTAssertEqual(requestedURL, url)
                return loaded
            },
            fileExists: { requestedURL in
                XCTAssertEqual(requestedURL, url)
                return true
            }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(reverted, loaded)
        XCTAssertFalse(reverted.isDirty)
    }

    func testRevertPropagatesReloadFailureForFileBackedDocument() {
        let url = URL(fileURLWithPath: "/tmp/Missing.md")
        let document = fileBackedDocument(url: url, displayName: "Missing.md", text: "# Local edit\n")
        let controller = DocumentRevertController(
            loadDocument: { _ in
                throw CocoaError(.fileReadNoSuchFile)
            },
            fileExists: { _ in true }
        )

        XCTAssertThrowsError(try controller.revertedDocument(from: document))
    }

    func testRevertDeletedFileBackedDocumentReturnsFreshUntitledDocumentWithoutReloading() throws {
        let url = URL(fileURLWithPath: "/tmp/Deleted.md")
        let document = fileBackedDocument(
            url: url,
            displayName: "Deleted.md",
            text: "# Disk version\n",
            savedText: "# Disk version\n"
        )
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Deleted documents should not be reloaded from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            fileExists: { requestedURL in
                XCTAssertEqual(requestedURL, url)
                return false
            }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(reverted.displayName, "Untitled.md")
        XCTAssertEqual(reverted.text, "")
        XCTAssertEqual(reverted.savedText, "")
        XCTAssertNil(reverted.fileURL)
        XCTAssertFalse(reverted.isDirty)
    }

    func testRevertDirtyDeletedFileBackedDocumentRequiresConfirmationBeforeDiscarding() throws {
        let url = URL(fileURLWithPath: "/tmp/Deleted.md")
        let document = fileBackedDocument(url: url, displayName: "Deleted.md", text: "# Local edit\n")
        var promptedDocument: MarkdownDocument?
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Deleted documents should not be reloaded from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            confirmRevert: { document in
                promptedDocument = document
                return true
            },
            fileExists: { _ in false }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(promptedDocument?.displayName, "Deleted.md")
        XCTAssertNil(reverted.fileURL)
        XCTAssertFalse(reverted.isDirty)
    }

    func testCancelingDirtyDeletedFileRevertLeavesDocumentUnchanged() throws {
        let url = URL(fileURLWithPath: "/tmp/Deleted.md")
        let document = fileBackedDocument(url: url, displayName: "Deleted.md", text: "# Local edit\n")
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Canceled reverts should not load from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            confirmRevert: { _ in false },
            fileExists: { _ in false }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(reverted, document)
        XCTAssertTrue(reverted.isDirty)
    }

    func testCancelingDeletedFileRevertKeepsTheOnlyCopyEvenWithoutLocalEdits() throws {
        let url = URL(fileURLWithPath: "/tmp/Deleted.md")
        let document = fileBackedDocument(url: url, displayName: "Deleted.md", text: "# Original\n")
        let controller = DocumentRevertController(
            loadDocument: { _ in
                XCTFail("Canceled reverts should not load from disk.")
                throw CocoaError(.fileReadNoSuchFile)
            },
            confirmRevert: { _ in false },
            fileExists: { _ in false }
        )

        let reverted = try controller.revertedDocument(from: document)

        XCTAssertEqual(reverted, document)
        XCTAssertFalse(reverted.isDirty)
    }

    private func fileBackedDocument(
        url: URL,
        displayName: String,
        text: String,
        savedText: String = "# Original\n"
    ) -> MarkdownDocument {
        MarkdownDocument(
            displayName: displayName,
            text: text,
            fileURL: url,
            savedText: savedText,
            loadedFileModificationDate: .distantPast
        )
    }
}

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

    func testSaveConflictPreservesBothVersionsUntilDraftIsSavedAsACopy() throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let originalURL = folder.appendingPathComponent("Conflict.md")
        let copyURL = folder.appendingPathComponent("Copy.md")
        let fileService = MarkdownFileService()
        try Data("# Saved\n".utf8).write(to: originalURL)
        var document = try fileService.load(originalURL)
        document.text = "# Local\n"
        try Data("# External\n".utf8).write(to: originalURL, options: .atomic)

        let controller = DocumentSaveController(saveDocument: fileService.save)
        let result = controller.save(&document, to: originalURL)

        XCTAssertFalse(result.didSave)
        XCTAssertNil(result.alert)
        XCTAssertEqual(result.externalChange?.url, originalURL)
        XCTAssertEqual(result.externalChange?.fingerprint.exists, true)
        XCTAssertTrue(document.isDirty)
        XCTAssertEqual(try String(contentsOf: originalURL, encoding: .utf8), "# External\n")
        XCTAssertEqual(document.text, "# Local\n")

        let saveAs = DocumentSaveAsController(saveDocument: fileService.save)
        XCTAssertTrue(saveAs.saveAs(&document, selectedURL: copyURL).didSave)
        XCTAssertEqual(try String(contentsOf: copyURL, encoding: .utf8), "# Local\n")
        XCTAssertEqual(try String(contentsOf: originalURL, encoding: .utf8), "# External\n")
    }

    func testExternalDeletionProducesRecoverableWarningWithoutRecreatingTheFile() throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Deleted.md")
        let fileService = MarkdownFileService()
        try Data("# Saved\n".utf8).write(to: url)
        var document = try fileService.load(url)
        document.text = "# Local\n"
        try FileManager.default.removeItem(at: url)

        let result = DocumentSaveController(saveDocument: fileService.save).save(&document, to: url)

        XCTAssertFalse(result.didSave)
        XCTAssertNil(result.alert)
        XCTAssertEqual(result.externalChange, ExternalChangeWarning(url: url, fingerprint: .missing))
        XCTAssertTrue(document.isDirty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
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
        XCTAssertNil(result.externalChange)
        XCTAssertTrue(document.isDirty)
    }
}

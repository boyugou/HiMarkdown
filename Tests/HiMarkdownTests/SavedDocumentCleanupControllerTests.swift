import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SavedDocumentCleanupControllerTests: XCTestCase {
    func testSavingAutosavedUntitledDocumentRemovesInternalFileAndClearsRecoveryDraft() throws {
        let directory = try makeTemporaryDirectory()
        let autosaveURL = directory.appendingPathComponent("Untitled.md")
        try "# Protected draft\n".write(to: autosaveURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        var clearedSessionID: UUID?
        let controller = SavedDocumentCleanupController(
            clearRecoveryDraft: {
                didClearRecoveryDraft = true
                clearedSessionID = $0
            },
            shouldRemoveAutosavedUntitledFile: { $0 == autosaveURL }
        )
        let previousDocument = autosavedUntitledDocument(fileURL: autosaveURL)

        let alert = controller.cleanupAfterSuccessfulSave(
            previousDocument: previousDocument, savedURL: directory.appendingPathComponent("Saved.md")
        )

        XCTAssertNil(alert)
        XCTAssertFalse(FileManager.default.fileExists(atPath: autosaveURL.path))
        XCTAssertTrue(didClearRecoveryDraft)
        XCTAssertEqual(clearedSessionID, previousDocument.sessionID)
    }

    func testSavingToAutosavePathKeepsNewlySavedFile() throws {
        let directory = try makeTemporaryDirectory()
        let autosaveURL = directory.appendingPathComponent("Untitled.md")
        try "# Saved by user\n".write(to: autosaveURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        let controller = SavedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true },
            shouldRemoveAutosavedUntitledFile: { $0 == autosaveURL }
        )

        let alert = controller.cleanupAfterSuccessfulSave(
            previousDocument: autosavedUntitledDocument(fileURL: autosaveURL),
            savedURL: autosaveURL
        )

        XCTAssertNil(alert)
        XCTAssertEqual(try String(contentsOf: autosaveURL, encoding: .utf8), "# Saved by user\n")
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testSavingNormalFileBackedDocumentDoesNotDeleteUserFileButClearsRecoveryDraft() throws {
        let directory = try makeTemporaryDirectory()
        let userFileURL = directory.appendingPathComponent("Notes.md")
        try "# User file\n".write(to: userFileURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        let controller = SavedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true }
        )
        let previousDocument = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Edited\n",
            fileURL: userFileURL,
            savedText: "# User file\n",
            loadedFileModificationDate: nil
        )

        let alert = controller.cleanupAfterSuccessfulSave(
            previousDocument: previousDocument, savedURL: userFileURL
        )

        XCTAssertNil(alert)
        XCTAssertTrue(FileManager.default.fileExists(atPath: userFileURL.path))
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testMissingAutosavedUntitledFileStillClearsRecoveryDraftWithoutAlert() throws {
        let directory = try makeTemporaryDirectory()
        let autosaveURL = directory.appendingPathComponent("Missing.md")
        var didClearRecoveryDraft = false
        let controller = SavedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true },
            shouldRemoveAutosavedUntitledFile: { $0 == autosaveURL }
        )
        let previousDocument = autosavedUntitledDocument(fileURL: autosaveURL)

        let alert = controller.cleanupAfterSuccessfulSave(
            previousDocument: previousDocument, savedURL: directory.appendingPathComponent("Saved.md")
        )

        XCTAssertNil(alert)
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testAutosavedUntitledFlagDoesNotDeleteFileOutsideTrustedAutosaveLocation() throws {
        let directory = try makeTemporaryDirectory()
        let userFileURL = directory.appendingPathComponent("User Note.md")
        try "# User file\n".write(to: userFileURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        let controller = SavedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true },
            shouldRemoveAutosavedUntitledFile: { _ in false }
        )
        let previousDocument = autosavedUntitledDocument(fileURL: userFileURL)

        let alert = controller.cleanupAfterSuccessfulSave(
            previousDocument: previousDocument, savedURL: directory.appendingPathComponent("Saved.md")
        )

        XCTAssertNil(alert)
        XCTAssertTrue(FileManager.default.fileExists(atPath: userFileURL.path))
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testCleanupFailureReturnsNonBlockingAlert() {
        let controller = SavedDocumentCleanupController(
            clearRecoveryDraft: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
        let previousDocument = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Saved\n",
            loadedFileModificationDate: nil
        )

        let alert = controller.cleanupAfterSuccessfulSave(
            previousDocument: previousDocument, savedURL: URL(fileURLWithPath: "/tmp/Draft.md")
        )

        XCTAssertEqual(alert?.title, "Document Error")
        XCTAssertTrue(alert?.message.contains("Saved Draft.md, but could not clear its local recovery draft.") == true)
    }

    private func autosavedUntitledDocument(fileURL: URL) -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: fileURL,
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownSavedCleanupTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

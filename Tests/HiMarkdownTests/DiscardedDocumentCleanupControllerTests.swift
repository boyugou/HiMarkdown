import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DiscardedDocumentCleanupControllerTests: XCTestCase {
    func testDiscardingAutosavedUntitledDocumentRemovesInternalFileAndClearsRecoveryDraft() throws {
        let directory = try makeTemporaryDirectory()
        let autosaveURL = directory.appendingPathComponent("Untitled.md")
        try "# Protected draft\n".write(to: autosaveURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        var clearedSessionID: UUID?
        let controller = DiscardedDocumentCleanupController(
            clearRecoveryDraft: {
                didClearRecoveryDraft = true
                clearedSessionID = $0
            },
            shouldRemoveAutosavedUntitledFile: { $0 == autosaveURL }
        )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: autosaveURL,
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        let alert = controller.cleanupAfterDiscarding(document)

        XCTAssertNil(alert)
        XCTAssertFalse(FileManager.default.fileExists(atPath: autosaveURL.path))
        XCTAssertTrue(didClearRecoveryDraft)
        XCTAssertEqual(clearedSessionID, document.sessionID)
    }

    func testDiscardingNormalFileBackedDocumentDoesNotDeleteUserFileButClearsRecoveryDraft() throws {
        let directory = try makeTemporaryDirectory()
        let userFileURL = directory.appendingPathComponent("Notes.md")
        try "# User file\n".write(to: userFileURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        let controller = DiscardedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true }
        )
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Edited\n",
            fileURL: userFileURL,
            savedText: "# User file\n",
            loadedFileModificationDate: nil
        )

        let alert = controller.cleanupAfterDiscarding(document)

        XCTAssertNil(alert)
        XCTAssertTrue(FileManager.default.fileExists(atPath: userFileURL.path))
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testMissingAutosavedUntitledFileStillClearsRecoveryDraftWithoutAlert() throws {
        let directory = try makeTemporaryDirectory()
        let autosaveURL = directory.appendingPathComponent("Missing.md")
        var didClearRecoveryDraft = false
        let controller = DiscardedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true },
            shouldRemoveAutosavedUntitledFile: { $0 == autosaveURL }
        )
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: autosaveURL,
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        let alert = controller.cleanupAfterDiscarding(document)

        XCTAssertNil(alert)
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testAutosavedUntitledFlagDoesNotDeleteFileOutsideTrustedAutosaveLocation() throws {
        let directory = try makeTemporaryDirectory()
        let userFileURL = directory.appendingPathComponent("User Note.md")
        try "# User file\n".write(to: userFileURL, atomically: true, encoding: .utf8)
        var didClearRecoveryDraft = false
        let controller = DiscardedDocumentCleanupController(
            clearRecoveryDraft: { _ in didClearRecoveryDraft = true },
            shouldRemoveAutosavedUntitledFile: { _ in false }
        )
        let document = MarkdownDocument(
            displayName: "User Note.md",
            text: "# User file\n",
            fileURL: userFileURL,
            savedText: "# User file\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        let alert = controller.cleanupAfterDiscarding(document)

        XCTAssertNil(alert)
        XCTAssertTrue(FileManager.default.fileExists(atPath: userFileURL.path))
        XCTAssertTrue(didClearRecoveryDraft)
    }

    func testCleanupFailureReturnsUserFacingAlert() throws {
        let controller = DiscardedDocumentCleanupController(
            clearRecoveryDraft: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Saved\n",
            loadedFileModificationDate: nil
        )

        let alert = controller.cleanupAfterDiscarding(document)

        XCTAssertEqual(alert?.title, "Document Error")
        XCTAssertTrue(alert?.message.contains("Could not discard Draft.md cleanly.") == true)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownDiscardCleanupTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

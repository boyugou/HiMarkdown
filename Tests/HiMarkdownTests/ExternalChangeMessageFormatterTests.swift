import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class ExternalChangeMessageFormatterTests: XCTestCase {
    func testCleanDocumentMessagePointsToRevertCommand() {
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Notes\n",
            fileURL: URL(fileURLWithPath: "/tmp/Notes.md"),
            savedText: "# Notes\n",
            loadedFileModificationDate: .distantPast
        )

        let message = ExternalChangeMessageFormatter.message(for: document)

        XCTAssertTrue(message.contains("Notes.md changed on disk"))
        XCTAssertTrue(message.contains("Revert to Saved"))
        XCTAssertTrue(message.contains("reload the disk version"))
    }

    func testDirtyDocumentMessageWarnsAboutBothVersions() {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Local edit\n",
            fileURL: URL(fileURLWithPath: "/tmp/Draft.md"),
            savedText: "# Original\n",
            loadedFileModificationDate: .distantPast
        )

        let message = ExternalChangeMessageFormatter.message(for: document)

        XCTAssertTrue(message.contains("Draft.md changed on disk"))
        XCTAssertTrue(message.contains("unsaved edits"))
        XCTAssertTrue(message.contains("Save As"))
        XCTAssertTrue(message.contains("Revert to Saved"))
    }

    func testCleanDeletedFileMessageDoesNotImplyReloadableDiskVersion() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Notes\n",
            fileURL: url,
            savedText: "# Notes\n",
            loadedFileModificationDate: .distantPast
        )

        let message = ExternalChangeMessageFormatter.message(
            for: document,
            warning: ExternalChangeWarning(url: url, fingerprint: .missing)
        )

        XCTAssertTrue(message.contains("Notes.md was deleted on disk"))
        XCTAssertTrue(message.contains("will not recreate"))
        XCTAssertTrue(message.contains("Save As"))
        XCTAssertTrue(message.contains("Revert to Saved"))
        XCTAssertFalse(message.contains("reload the disk version"))
    }

    func testDirtyDeletedFileMessageProtectsLocalEdits() {
        let url = URL(fileURLWithPath: "/tmp/Draft.md")
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Local edit\n",
            fileURL: url,
            savedText: "# Original\n",
            loadedFileModificationDate: .distantPast
        )

        let message = ExternalChangeMessageFormatter.message(
            for: document,
            warning: ExternalChangeWarning(url: url, fingerprint: .missing)
        )

        XCTAssertTrue(message.contains("Draft.md was deleted on disk"))
        XCTAssertTrue(message.contains("unsaved edits"))
        XCTAssertTrue(message.contains("will not recreate or overwrite"))
        XCTAssertTrue(message.contains("Save As"))
        XCTAssertTrue(message.contains("Revert to Saved"))
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class RecoveryDraftControllerTests: XCTestCase {
    func testPersistenceFailureReturnsUserFacingAlert() {
        let controller = RecoveryDraftController(
            storeDraft: { _ in throw CocoaError(.fileWriteNoPermission) },
            loadDrafts: { [] }
        )

        let alert = controller.persistRecoveryDraft(for: document())

        XCTAssertEqual(alert?.title, "Crash Recovery Error")
        XCTAssertTrue(alert?.message.contains("Could not update the crash recovery draft.") == true)
    }

    func testLoadFailureReturnsUserFacingAlert() {
        let controller = RecoveryDraftController(
            storeDraft: { _ in },
            loadDrafts: { throw CocoaError(.fileReadCorruptFile) }
        )

        let result = controller.restoreRecoveryDraftsIfAvailable()

        XCTAssertNil(result.document)
        XCTAssertEqual(result.alert?.title, "Crash Recovery Error")
        XCTAssertTrue(result.alert?.message.contains("Could not restore the crash recovery drafts.") == true)
    }

    func testRecoveredDraftRestoresDocumentWithoutAlert() {
        let draft = RecoveredMarkdownDraft(
            displayName: "Draft.md",
            text: "# Unsaved\n",
            fileURL: URL(fileURLWithPath: "/tmp/Draft.md"),
            savedText: "# Saved\n",
            lineEnding: .lf,
            textEncoding: .utf8,
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let controller = RecoveryDraftController(
            storeDraft: { _ in },
            loadDrafts: { [draft] }
        )

        let result = controller.restoreRecoveryDraftsIfAvailable()

        XCTAssertEqual(result.document?.displayName, "Recovered Draft.md")
        XCTAssertNil(result.alert)
    }

    func testMultipleRecoveredDraftsRestoreMultipleDocumentsWithoutAlert() {
        let first = RecoveredMarkdownDraft(
            displayName: "One.md",
            text: "# One\n",
            fileURL: nil,
            savedText: "",
            lineEnding: .lf,
            textEncoding: .utf8,
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let second = RecoveredMarkdownDraft(
            displayName: "Two.md",
            text: "# Two\n",
            fileURL: nil,
            savedText: "",
            lineEnding: .lf,
            textEncoding: .utf8,
            createdAt: Date(timeIntervalSince1970: 2)
        )
        let controller = RecoveryDraftController(
            storeDraft: { _ in },
            loadDrafts: { [first, second] }
        )

        let result = controller.restoreRecoveryDraftsIfAvailable()

        XCTAssertEqual(result.documents.map(\.displayName), ["Recovered One.md", "Recovered Two.md"])
        XCTAssertNil(result.alert)
    }

    func testRecoveredAutosavedUntitledDraftRestoresAsDirtyDocumentWithoutInternalFileURL() throws {
        let draft = RecoveredMarkdownDraft(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            lineEnding: .lf,
            textEncoding: .utf8,
            isAutosavedUntitled: true,
            createdAt: Date(timeIntervalSince1970: 2)
        )
        let controller = RecoveryDraftController(
            storeDraft: { _ in },
            loadDrafts: { [draft] }
        )

        let result = controller.restoreRecoveryDraftsIfAvailable()

        let document = try XCTUnwrap(result.document)
        XCTAssertEqual(document.displayName, "Recovered Untitled.md")
        XCTAssertNil(document.fileURL)
        XCTAssertEqual(document.savedText, "")
        XCTAssertTrue(document.isDirty)
        XCTAssertFalse(document.isAutosavedUntitled)
        XCTAssertNil(result.alert)
    }

    private func document() -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Draft.md",
            text: "# Unsaved\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
    }
}

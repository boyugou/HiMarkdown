import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class DocumentReplacementControllerTests: XCTestCase {
    func testCleanDocumentCanBeReplacedWithoutPromptingOrSaving() {
        let document = cleanDocument()
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { _ in
                XCTFail("Clean documents should not prompt before replacement.")
                return .cancel
            },
            saveDocument: {
                XCTFail("Clean documents should not save before replacement.")
                return false
            }
        )

        XCTAssertTrue(controller.canReplace(document))
    }

    func testAutosavedUntitledDocumentPromptsBeforeReplacementEvenWhenClean() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        var didPrompt = false
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { receivedDocument in
                didPrompt = true
                XCTAssertEqual(receivedDocument.displayName, "Untitled.md")
                return .cancel
            },
            saveDocument: {
                XCTFail("Canceling replacement should not save.")
                return true
            }
        )

        XCTAssertFalse(controller.canReplace(document))
        XCTAssertTrue(didPrompt)
    }

    func testDirtyDocumentCanBeReplacedAfterDiscardDecision() {
        let document = dirtyDocument()
        var didSave = false
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { receivedDocument in
                XCTAssertEqual(receivedDocument.displayName, "Dirty.md")
                return .discard
            },
            saveDocument: {
                didSave = true
                return true
            }
        )

        XCTAssertTrue(controller.canReplace(document))
        XCTAssertFalse(didSave)
    }

    func testDiscardDecisionNotifiesCallerToClearRecoverableDraftsBeforeReplacement() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        var discardedDocument: MarkdownDocument?
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { _ in .discard },
            saveDocument: {
                XCTFail("Discarding replacement should not save.")
                return true
            },
            discardDocument: { document in
                discardedDocument = document
                return true
            }
        )

        XCTAssertTrue(controller.canReplace(document))
        XCTAssertEqual(discardedDocument, document)
    }

    func testDiscardCleanupFailurePreventsReplacement() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { _ in .discard },
            saveDocument: { true },
            discardDocument: { _ in false }
        )

        XCTAssertFalse(controller.canReplace(document))
    }

    func testDirtyDocumentCanBeReplacedAfterSuccessfulSaveDecision() {
        let document = dirtyDocument()
        var didSave = false
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { _ in .save },
            saveDocument: {
                didSave = true
                return true
            }
        )

        XCTAssertTrue(controller.canReplace(document))
        XCTAssertTrue(didSave)
    }

    func testDirtyDocumentCannotBeReplacedWhenSaveFails() {
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { _ in .save },
            saveDocument: { false }
        )

        XCTAssertFalse(controller.canReplace(dirtyDocument()))
    }

    func testDirtyDocumentCannotBeReplacedAfterCancelDecision() {
        let controller = DocumentReplacementController(
            promptForUnsavedChanges: { _ in .cancel },
            saveDocument: {
                XCTFail("Canceling replacement should not save.")
                return true
            }
        )

        XCTAssertFalse(controller.canReplace(dirtyDocument()))
    }

    private func cleanDocument() -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )
    }

    private func dirtyDocument() -> MarkdownDocument {
        MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
    }
}

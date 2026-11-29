import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class DocumentCloseDecisionTests: XCTestCase {
    func testCleanDocumentCanCloseWithoutSavingOrPrompting() {
        let document = MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in
                XCTFail("Clean documents should not show an unsaved changes prompt.")
                return .cancel
            },
            saveDocument: {
                XCTFail("Clean documents should not be saved before closing.")
                return false
            }
        )

        XCTAssertTrue(closer.shouldClose(document))
    }

    func testAutosavedUntitledDocumentPromptsBeforeClosingEvenWhenClean() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        var didPrompt = false
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { receivedDocument in
                didPrompt = true
                XCTAssertEqual(receivedDocument.displayName, "Untitled.md")
                return .cancel
            },
            saveDocument: {
                XCTFail("Canceling close should not save.")
                return true
            }
        )

        XCTAssertFalse(closer.shouldClose(document))
        XCTAssertTrue(didPrompt)
    }

    func testDirtyDocumentCanCloseAfterSuccessfulSaveDecision() {
        let document = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
        var didSave = false
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { receivedDocument in
                XCTAssertEqual(receivedDocument.displayName, "Dirty.md")
                return .save
            },
            saveDocument: {
                didSave = true
                return true
            }
        )

        XCTAssertTrue(closer.shouldClose(document))
        XCTAssertTrue(didSave)
    }

    func testDirtyDocumentCannotCloseWhenSaveFails() {
        let document = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in .save },
            saveDocument: { false }
        )

        XCTAssertFalse(closer.shouldClose(document))
    }

    func testDirtyDocumentCanCloseAfterDiscardDecision() {
        let document = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
        var didSave = false
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in .discard },
            saveDocument: {
                didSave = true
                return true
            }
        )

        XCTAssertTrue(closer.shouldClose(document))
        XCTAssertFalse(didSave)
    }

    func testDiscardDecisionNotifiesCallerToClearRecoverableDraftsBeforeClosing() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        var discardedDocument: MarkdownDocument?
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in .discard },
            saveDocument: {
                XCTFail("Discarding should not save.")
                return true
            },
            discardDocument: { document in
                discardedDocument = document
                return true
            }
        )

        XCTAssertTrue(closer.shouldClose(document))
        XCTAssertEqual(discardedDocument, document)
    }

    func testDiscardCleanupFailurePreventsClosing() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in .discard },
            saveDocument: { true },
            discardDocument: { _ in false }
        )

        XCTAssertFalse(closer.shouldClose(document))
    }

    func testDirtyDocumentCannotCloseAfterCancelDecision() {
        let document = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { _ in .cancel },
            saveDocument: { true }
        )

        XCTAssertFalse(closer.shouldClose(document))
    }

    func testCloseAllPromptsEveryDirtyDocumentInOrder() {
        let clean = MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )
        let firstDirty = MarkdownDocument(
            displayName: "A.md",
            text: "# A edited\n",
            fileURL: nil,
            savedText: "# A\n",
            loadedFileModificationDate: nil
        )
        let secondDirty = MarkdownDocument(
            displayName: "B.md",
            text: "# B edited\n",
            fileURL: nil,
            savedText: "# B\n",
            loadedFileModificationDate: nil
        )
        var prepared: [String] = []
        var prompted: [String] = []
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { document in
                prompted.append(document.displayName)
                return .discard
            },
            saveDocument: {
                XCTFail("Discarding should not save.")
                return false
            }
        )

        XCTAssertTrue(closer.shouldCloseAll([clean, firstDirty, secondDirty]) { document in
            prepared.append(document.displayName)
        })
        XCTAssertEqual(prepared, ["A.md", "B.md"])
        XCTAssertEqual(prompted, ["A.md", "B.md"])
    }

    func testCloseAllStopsAtFirstCancel() {
        let firstDirty = MarkdownDocument(
            displayName: "A.md",
            text: "# A edited\n",
            fileURL: nil,
            savedText: "# A\n",
            loadedFileModificationDate: nil
        )
        let secondDirty = MarkdownDocument(
            displayName: "B.md",
            text: "# B edited\n",
            fileURL: nil,
            savedText: "# B\n",
            loadedFileModificationDate: nil
        )
        var prepared: [String] = []
        var prompted: [String] = []
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { document in
                prompted.append(document.displayName)
                return document.displayName == "A.md" ? .cancel : .discard
            },
            saveDocument: {
                XCTFail("Canceling should not save.")
                return false
            }
        )

        XCTAssertFalse(closer.shouldCloseAll([firstDirty, secondDirty]) { document in
            prepared.append(document.displayName)
        })
        XCTAssertEqual(prepared, ["A.md"])
        XCTAssertEqual(prompted, ["A.md"])
    }

    func testCancelAfterADiscardNeverRunsTheEarlierDiscard() {
        let first = MarkdownDocument(
            displayName: "A.md", text: "# A edited\n", fileURL: nil, savedText: "# A\n", loadedFileModificationDate: nil
        )
        let second = MarkdownDocument(
            displayName: "B.md", text: "# B edited\n", fileURL: nil, savedText: "# B\n", loadedFileModificationDate: nil
        )
        var discarded: [String] = []
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { document in document.displayName == "A.md" ? .discard : .cancel },
            saveDocument: { true },
            discardDocument: { document in
                discarded.append(document.displayName)
                return true
            }
        )

        XCTAssertFalse(closer.shouldCloseAll([first, second]) { _ in })
        XCTAssertEqual(discarded, [], "cancelling the close must leave every document, draft, and backing file untouched")
    }

    func testDiscardsRunOnlyOnceEveryDecisionIsMade() {
        let first = MarkdownDocument(
            displayName: "A.md", text: "# A edited\n", fileURL: nil, savedText: "# A\n", loadedFileModificationDate: nil
        )
        let second = MarkdownDocument(
            displayName: "B.md", text: "# B edited\n", fileURL: nil, savedText: "# B\n", loadedFileModificationDate: nil
        )
        var events: [String] = []
        let closer = DocumentCloseDecisionController(
            promptForUnsavedChanges: { document in
                events.append("prompt \(document.displayName)")
                return .discard
            },
            saveDocument: { true },
            discardDocument: { document in
                events.append("discard \(document.displayName)")
                return true
            }
        )

        XCTAssertTrue(closer.shouldCloseAll([first, second]) { _ in })
        XCTAssertEqual(events, ["prompt A.md", "prompt B.md", "discard A.md", "discard B.md"])
    }
}

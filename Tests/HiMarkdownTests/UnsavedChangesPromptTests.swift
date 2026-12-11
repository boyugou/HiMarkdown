import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class UnsavedChangesPromptTests: XCTestCase {
    func testCleanDocumentCanBeReplacedWithoutPrompting() {
        let document = MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )
        var didPresentPrompt = false
        let prompt = UnsavedChangesPrompt { _ in
            didPresentPrompt = true
            return .cancel
        }

        XCTAssertEqual(prompt.decision(for: document), .discard)
        XCTAssertFalse(didPresentPrompt)
    }

    func testAutosavedUntitledDocumentUsesPromptDecisionEvenWhenClean() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )
        var didPresentPrompt = false
        let prompt = UnsavedChangesPrompt { receivedDocument in
            didPresentPrompt = true
            XCTAssertEqual(receivedDocument.displayName, "Untitled.md")
            return .save
        }

        XCTAssertEqual(prompt.decision(for: document), .save)
        XCTAssertTrue(didPresentPrompt)
    }

    func testFocusedCellDraftPromptsBeforeTheCleanDocumentChanges() {
        let document = MarkdownDocument.empty
        let prompt = UnsavedChangesPrompt { target in
            XCTAssertEqual(target.sessionID, document.sessionID)
            XCTAssertFalse(target.isDirty)
            return .cancel
        }

        XCTAssertEqual(prompt.decision(for: document, hasPendingEdit: true), .cancel)
    }

    func testDirtyDocumentUsesPromptDecision() {
        let document = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
        let prompt = UnsavedChangesPrompt { receivedDocument in
            XCTAssertEqual(receivedDocument.displayName, "Dirty.md")
            return .save
        }

        XCTAssertEqual(prompt.decision(for: document), .save)
    }
}

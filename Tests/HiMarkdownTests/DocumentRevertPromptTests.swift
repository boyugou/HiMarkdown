import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class DocumentRevertPromptTests: XCTestCase {
    func testCleanDocumentCanRevertWithoutPrompting() {
        let document = MarkdownDocument(
            displayName: "Clean.md",
            text: "# Clean\n",
            fileURL: nil,
            savedText: "# Clean\n",
            loadedFileModificationDate: nil
        )
        var didPresentPrompt = false
        let prompt = DocumentRevertPrompt { _, _ in
            didPresentPrompt = true
            return false
        }

        XCTAssertTrue(prompt.shouldRevert(document))
        XCTAssertFalse(didPresentPrompt)
    }

    func testDirtyDocumentUsesPromptDecision() {
        let document = MarkdownDocument(
            displayName: "Dirty.md",
            text: "# Edited\n",
            fileURL: nil,
            savedText: "# Original\n",
            loadedFileModificationDate: nil
        )
        let prompt = DocumentRevertPrompt { receivedDocument, presentation in
            XCTAssertEqual(receivedDocument.displayName, "Dirty.md")
            XCTAssertEqual(presentation.message, "Revert Dirty.md to the last saved version?")
            return false
        }

        XCTAssertFalse(prompt.shouldRevert(document))
    }

    func testDirtyDeletedFilePromptUsesDiscardPresentation() {
        let url = URL(fileURLWithPath: "/tmp/Deleted.md")
        let document = MarkdownDocument(
            displayName: "Deleted.md",
            text: "# Local edit\n",
            fileURL: url,
            savedText: "# Original\n",
            loadedFileModificationDate: .distantPast
        )
        let prompt = DocumentRevertPrompt(
            presentPrompt: { receivedDocument, presentation in
                XCTAssertEqual(receivedDocument.displayName, "Deleted.md")
                XCTAssertEqual(presentation.message, "Discard local state for Deleted.md?")
                XCTAssertEqual(presentation.confirmButtonTitle, "Discard")
                return true
            },
            fileExists: { receivedURL in
                XCTAssertEqual(receivedURL, url)
                return false
            }
        )

        XCTAssertTrue(prompt.shouldRevert(document))
    }
}

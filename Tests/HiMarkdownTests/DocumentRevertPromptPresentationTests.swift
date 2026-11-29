import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentRevertPromptPresentationTests: XCTestCase {
    func testDirtyUnsavedDocumentExplainsDiscardedChanges() {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\nUnsaved\n",
            fileURL: nil,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil
        )

        let presentation = DocumentRevertPromptPresentation(document: document)

        XCTAssertEqual(presentation.message, "Revert Draft.md to the last saved version?")
        XCTAssertEqual(presentation.informativeText, "Your current unsaved changes will be discarded.")
        XCTAssertEqual(presentation.confirmButtonTitle, "Revert")
        XCTAssertEqual(presentation.cancelButtonTitle, "Cancel")
        XCTAssertEqual(presentation.alertStyle, .warning)
    }

    func testFileBackedDocumentMentionsDiskReload() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Notes.md")
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Local edit\n",
            fileURL: url,
            savedText: "# Original\n",
            loadedFileModificationDate: .distantPast
        )

        let presentation = DocumentRevertPromptPresentation(document: document)

        XCTAssertEqual(
            presentation.informativeText,
            "Hi Markdown will discard your current edits and reload /Users/alex/Documents/Notes.md from disk."
        )
    }

    func testDeletedFileBackedDocumentDoesNotPromiseDiskReload() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Deleted.md")
        let document = MarkdownDocument(
            displayName: "Deleted.md",
            text: "# Local edit\n",
            fileURL: url,
            savedText: "# Original\n",
            loadedFileModificationDate: .distantPast
        )

        let presentation = DocumentRevertPromptPresentation(document: document, fileExists: false)

        XCTAssertEqual(presentation.message, "Discard local state for Deleted.md?")
        XCTAssertEqual(
            presentation.informativeText,
            "The original file was deleted on disk. Hi Markdown will discard this local document state and return to a new untitled document."
        )
        XCTAssertEqual(presentation.confirmButtonTitle, "Discard")
        XCTAssertFalse(presentation.informativeText.contains("reload"))
    }
}

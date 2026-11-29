import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class UnsavedChangesPromptPresentationTests: XCTestCase {
    func testDirtyDocumentPresentationWarnsBeforeDiscardingEdits() {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\nEdited\n",
            fileURL: nil,
            savedText: "# Draft\n",
            loadedFileModificationDate: nil
        )

        let presentation = UnsavedChangesPromptPresentation(document: document)

        XCTAssertEqual(presentation.message, "Save changes to Draft.md before closing?")
        XCTAssertEqual(presentation.informativeText, "If you don't save, your changes will be permanently discarded.")
        XCTAssertEqual(presentation.saveButtonTitle, "Save")
        XCTAssertEqual(presentation.discardButtonTitle, "Discard Changes")
        XCTAssertEqual(presentation.cancelButtonTitle, "Cancel")
        XCTAssertEqual(presentation.alertStyle, .warning)
    }

    func testFileBackedDocumentPresentationMentionsPlainMarkdownFile() {
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Edited\n",
            fileURL: URL(fileURLWithPath: "/Users/alex/Documents/Notes.md"),
            savedText: "# Saved\n",
            loadedFileModificationDate: .distantPast
        )

        let presentation = UnsavedChangesPromptPresentation(document: document)

        XCTAssertEqual(
            presentation.informativeText,
            "If you don't save, your changes to /Users/alex/Documents/Notes.md will be permanently discarded."
        )
    }

    func testAutosavedUntitledPresentationDoesNotExposeInternalAutosavePath() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Protected draft\n",
            fileURL: URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md"),
            savedText: "# Protected draft\n",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        let presentation = UnsavedChangesPromptPresentation(document: document)

        XCTAssertEqual(presentation.message, "Save changes to Untitled.md before closing?")
        XCTAssertEqual(
            presentation.informativeText,
            "This untitled document is only protected by local autosave. Choose Save to keep it as a Markdown file, or discard it to remove the draft."
        )
    }
}

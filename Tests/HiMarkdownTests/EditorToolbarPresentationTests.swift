import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorToolbarPresentationTests: XCTestCase {
    func testSavedFileBackedDocumentBuildsReadableToolbarState() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Research/LongForm/Notes/Plan.md")
        let document = MarkdownDocument(
            displayName: "Plan.md",
            text: "# Plan\n",
            fileURL: url,
            savedText: "# Plan\n",
            loadedFileModificationDate: nil
        )

        let presentation = EditorToolbarPresentation(document: document)

        XCTAssertEqual(presentation.title, "Plan.md")
        XCTAssertFalse(presentation.showsUnsavedChangesIndicator)
        // statusLine mirrors EditorStatusSummary.line, which now appends the
        // reading-time affordance ("1 min read") after the counts.
        XCTAssertEqual(presentation.statusLine, "Saved · 1 word · 5 characters · 1 min read · …/Notes/Plan.md")
        XCTAssertEqual(presentation.statusHelp, "/Users/alex/Documents/Research/LongForm/Notes/Plan.md")
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Plan.md, saved, 1 word, 5 characters, 1 min read, stored at /Users/alex/Documents/Research/LongForm/Notes/Plan.md"
        )
    }

    func testDirtyUnsavedDocumentBuildsReadableToolbarState() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "Draft words",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let presentation = EditorToolbarPresentation(document: document)

        XCTAssertEqual(presentation.title, "Untitled.md")
        XCTAssertTrue(presentation.showsUnsavedChangesIndicator)
        XCTAssertEqual(presentation.statusLine, "Edited · 2 words · 11 characters · 1 min read · Unsaved")
        XCTAssertEqual(presentation.statusHelp, "Not saved yet")
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Untitled.md, edited, 2 words, 11 characters, 1 min read, not saved yet"
        )
    }

    func testAutosavedUntitledDocumentKeepsInternalPathOutOfToolbarState() {
        let autosaveURL =
            URL(fileURLWithPath: "/Users/alex/Library/Application Support/HiMarkdown/Autosave/Untitled.md")
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "Draft words",
            fileURL: autosaveURL,
            savedText: "Draft words",
            loadedFileModificationDate: nil,
            isAutosavedUntitled: true
        )

        let presentation = EditorToolbarPresentation(document: document)

        XCTAssertEqual(presentation.title, "Untitled.md")
        XCTAssertFalse(presentation.showsUnsavedChangesIndicator)
        XCTAssertEqual(presentation.statusLine, "Saved · 2 words · 11 characters · 1 min read · Autosaved locally")
        XCTAssertEqual(
            presentation.statusHelp,
            "This untitled document is being protected by local autosave until you choose Save."
        )
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Untitled.md, saved, 2 words, 11 characters, 1 min read, autosaved locally"
        )
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorStatusSummaryTests: XCTestCase {
    func testUnsavedDocumentUsesCompactUnsavedStatus() {
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "One two\n",
            fileURL: nil,
            savedText: "One two\n",
            loadedFileModificationDate: nil
        )

        let summary = EditorStatusSummary(document: document)

        // Reading time ("1 min read") is appended after the counts for any
        // non-empty content; see ReadingTime.displayText.
        XCTAssertEqual(summary.line, "Saved · 2 words · 8 characters · 1 min read · Unsaved")
        XCTAssertEqual(summary.help, "Not saved yet")
    }

    func testDirtyDocumentMarksEditedStatus() {
        let document = MarkdownDocument(
            displayName: "Draft.md",
            text: "Changed text",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        let summary = EditorStatusSummary(document: document)

        XCTAssertTrue(summary.line.hasPrefix("Edited · 2 words · 12 characters · 1 min read"))
    }

    func testShortFilePathIsDisplayedDirectlyAndKeptAsHelp() {
        let url = URL(fileURLWithPath: "/tmp/Note.md")
        let document = MarkdownDocument(
            displayName: "Note.md",
            text: "# Note\n",
            fileURL: url,
            savedText: "# Note\n",
            loadedFileModificationDate: nil
        )

        let summary = EditorStatusSummary(document: document)

        XCTAssertEqual(summary.line, "Saved · 1 word · 5 characters · 1 min read · /tmp/Note.md")
        XCTAssertEqual(summary.help, "/tmp/Note.md")
    }

    func testSingularCountsUsePolishedLabels() {
        let document = MarkdownDocument(
            displayName: "One.md",
            text: "A",
            fileURL: nil,
            savedText: "A",
            loadedFileModificationDate: nil
        )

        let summary = EditorStatusSummary(document: document)

        XCTAssertEqual(summary.line, "Saved · 1 word · 1 character · 1 min read · Unsaved")
    }

    func testAutosavedUntitledDocumentDoesNotExposeInternalPath() {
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

        let summary = EditorStatusSummary(document: document)

        XCTAssertEqual(summary.line, "Saved · 2 words · 11 characters · 1 min read · Autosaved locally")
        XCTAssertEqual(
            summary.help,
            "This untitled document is being protected by local autosave until you choose Save."
        )
    }

    func testLongFilePathUsesParentAndFileNameButHelpKeepsFullPath() {
        let url = URL(fileURLWithPath: "/Users/example/Documents/Research/Projects/VeryLongMarkdownFolder/Chapter.md")
        let document = MarkdownDocument(
            displayName: "Chapter.md",
            text: "# Chapter\n",
            fileURL: url,
            savedText: "# Chapter\n",
            loadedFileModificationDate: nil
        )

        let summary = EditorStatusSummary(document: document)

        XCTAssertEqual(summary.line, "Saved · 1 word · 8 characters · 1 min read · …/VeryLongMarkdownFolder/Chapter.md")
        XCTAssertEqual(summary.help, "/Users/example/Documents/Research/Projects/VeryLongMarkdownFolder/Chapter.md")
    }
}

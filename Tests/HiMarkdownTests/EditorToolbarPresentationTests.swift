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
        let autosaveURL = URL(fileURLWithPath: "/Users/alex/Library/Application Support/HiMarkdown/Autosave/Untitled.md")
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
        XCTAssertEqual(presentation.statusHelp, "This untitled document is being protected by local autosave until you choose Save.")
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Untitled.md, saved, 2 words, 11 characters, 1 min read, autosaved locally"
        )
    }

    func testExternalChangeWarningAddsPersistentToolbarState() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Notes/Conflict.md")
        let document = MarkdownDocument(
            displayName: "Conflict.md",
            text: "Disk version",
            fileURL: url,
            savedText: "Disk version",
            loadedFileModificationDate: nil
        )

        let presentation = EditorToolbarPresentation(
            document: document,
            externalChangeWarning: ExternalChangeWarning(
                url: url,
                fingerprint: ExternalFileFingerprint(
                    exists: true,
                    modificationDate: Date(timeIntervalSince1970: 10),
                    fileSize: 12
                )
            )
        )

        XCTAssertFalse(presentation.showsUnsavedChangesIndicator)
        XCTAssertTrue(presentation.showsExternalChangeWarning)
        XCTAssertEqual(
            presentation.statusLine,
            "Changed on disk · Saved · 2 words · 12 characters · 1 min read · /Users/alex/Documents/Notes/Conflict.md"
        )
        XCTAssertEqual(
            presentation.statusHelp,
            "This file changed on disk. Use Save As to keep local edits, or Revert to Saved to reload the disk version."
        )
        XCTAssertEqual(presentation.externalChangeHelp, presentation.statusHelp)
        XCTAssertEqual(presentation.externalChangeSaveAsTitle, "Save As…")
        XCTAssertEqual(presentation.externalChangeRevertTitle, "Revert")
        XCTAssertEqual(presentation.externalChangeAccessibilityLabel, "Changed on disk")
        XCTAssertEqual(presentation.externalChangeRevertHelp, "Reload the version currently on disk.")
        XCTAssertEqual(presentation.externalChangeRevertAccessibilityLabel, "Revert to the disk version")
        XCTAssertTrue(presentation.accessibilityLabel.contains("changed on disk"))
        XCTAssertTrue(presentation.accessibilityLabel.contains("saved"))
    }

    func testExternalChangeWarningKeepsDirtyIndicatorWhenLocalEditsExist() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Notes/Conflict.md")
        let document = MarkdownDocument(
            displayName: "Conflict.md",
            text: "Local edit",
            fileURL: url,
            savedText: "Disk version",
            loadedFileModificationDate: nil
        )

        let presentation = EditorToolbarPresentation(
            document: document,
            externalChangeWarning: ExternalChangeWarning(
                url: url,
                fingerprint: ExternalFileFingerprint(
                    exists: true,
                    modificationDate: Date(timeIntervalSince1970: 10),
                    fileSize: 12
                )
            )
        )

        XCTAssertTrue(presentation.showsUnsavedChangesIndicator)
        XCTAssertTrue(presentation.showsExternalChangeWarning)
        XCTAssertTrue(presentation.statusLine.hasPrefix("Changed on disk · Edited"))
        XCTAssertTrue(presentation.statusHelp.contains("Save As"))
        XCTAssertTrue(presentation.statusHelp.contains("Revert to Saved"))
        XCTAssertTrue(presentation.accessibilityLabel.contains("changed on disk"))
        XCTAssertTrue(presentation.accessibilityLabel.contains("edited"))
    }

    func testDeletedExternalFileWarningUsesAccurateToolbarCopy() {
        let url = URL(fileURLWithPath: "/Users/alex/Documents/Notes/Deleted.md")
        let document = MarkdownDocument(
            displayName: "Deleted.md",
            text: "Local edit",
            fileURL: url,
            savedText: "Disk version",
            loadedFileModificationDate: nil
        )

        let presentation = EditorToolbarPresentation(
            document: document,
            externalChangeWarning: ExternalChangeWarning(url: url, fingerprint: .missing)
        )

        XCTAssertTrue(presentation.showsUnsavedChangesIndicator)
        XCTAssertTrue(presentation.showsExternalChangeWarning)
        XCTAssertTrue(presentation.statusLine.hasPrefix("Deleted on disk · Edited"))
        XCTAssertEqual(
            presentation.statusHelp,
            "This file was deleted on disk. Use Save As to keep this document in a new Markdown file, or Revert to Saved to discard the local document state."
        )
        XCTAssertEqual(presentation.externalChangeAccessibilityLabel, "Deleted on disk")
        XCTAssertEqual(
            presentation.externalChangeRevertHelp,
            "Discard the local document state for the deleted file."
        )
        XCTAssertEqual(
            presentation.externalChangeRevertAccessibilityLabel,
            "Discard local state for the deleted file"
        )
        XCTAssertTrue(presentation.accessibilityLabel.contains("deleted on disk"))
        XCTAssertFalse(presentation.statusHelp.contains("reload the disk version"))
    }
}

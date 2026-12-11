import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDocumentDisplayedTitleTests: XCTestCase {
    private func makeDocument(displayName: String, text: String, fileURL: URL? = nil) -> MarkdownDocument {
        MarkdownDocument(
            displayName: displayName,
            text: text,
            fileURL: fileURL,
            savedText: text,
            loadedFileModificationDate: nil
        )
    }

    func testUntitledDocumentUsesFirstHeading() {
        let document = makeDocument(displayName: "Untitled.md", text: "# Project Notes\n\nBody")
        XCTAssertEqual(document.displayedTitle, "Project Notes")
    }

    func testWindowTitleAndSaveSuggestionUseTheHeadingOutsideCode() {
        let source = """
        ```python
        # Read input
        print("demo")
        ```

        # Actual document title

        Body marker.
        """
        let document = makeDocument(displayName: "Untitled.md", text: source)
        XCTAssertEqual(document.displayedTitle, "Actual document title")
        XCTAssertEqual(MarkdownSaveURLResolver.defaultFileName(for: document), "Actual document title.md")
    }

    func testUntitledDocumentWithNoHeadingFallsBackToDisplayName() {
        let document = makeDocument(displayName: "Untitled.md", text: "Just prose with no heading.")
        XCTAssertEqual(document.displayedTitle, "Untitled.md")
    }

    func testNamedDocumentKeepsItsDisplayName() {
        let url = URL(fileURLWithPath: "/tmp/notes.md")
        let document = makeDocument(displayName: "notes.md", text: "# Other Heading", fileURL: url)
        XCTAssertEqual(document.displayedTitle, "notes.md")
    }

    func testUntitledStemRegardlessOfExtensionUsesHeading() {
        let document = makeDocument(displayName: "Untitled", text: "## Second-level heading\n\nbody")
        XCTAssertEqual(document.displayedTitle, "Second-level heading")
    }

    func testHeadingExtractionStripsInlineMarkup() {
        let document = makeDocument(
            displayName: "Untitled.md",
            text: "# Project **v2** notes\n\nBody"
        )
        XCTAssertEqual(document.displayedTitle, "Project v2 notes")
    }
}

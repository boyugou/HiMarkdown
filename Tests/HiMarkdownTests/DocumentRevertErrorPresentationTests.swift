import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentRevertErrorPresentationTests: XCTestCase {
    func testRevertFailureUsesDocumentErrorWithDocumentNameAndUnderlyingReason() {
        let document = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Local edit\n",
            fileURL: URL(fileURLWithPath: "/tmp/Notes.md"),
            savedText: "# Original\n",
            loadedFileModificationDate: .distantPast
        )
        let presentation = DocumentRevertErrorPresentation(
            document: document,
            error: CocoaError(.fileReadNoSuchFile)
        )

        XCTAssertEqual(presentation.alert.title, "Document Error")
        XCTAssertTrue(presentation.alert.message.contains("Could not revert Notes.md:"))
        XCTAssertTrue(presentation.alert.message.contains(CocoaError(.fileReadNoSuchFile).localizedDescription))
    }
}

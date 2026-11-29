import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `DocumentStatistics.compute` is the single statistics computation: the
/// debounced keystroke path (EditorWorkspaceView) and the synchronous cached
/// path (MarkdownDocument.statistics) must agree on every field.
final class DocumentStatisticsComputeTests: XCTestCase {
    func testComputeMatchesDocumentStatistics() {
        let text = """
        # Title

        A paragraph with **bold** words and a [link](https://example.com).

        - item one
        - item two

        ```swift
        let code = 1
        ```

        中文内容也计入字数。Final sentence!
        """
        let document = MarkdownDocument(
            displayName: "t",
            text: text,
            fileURL: nil,
            savedText: text,
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(DocumentStatistics.compute(for: text), document.statistics)
    }

    func testComputeOnEmptyText() {
        let computed = DocumentStatistics.compute(for: "")
        XCTAssertEqual(computed.words, 0)
        XCTAssertEqual(computed.lines, 0)
        XCTAssertEqual(computed.characters, 0)
    }
}

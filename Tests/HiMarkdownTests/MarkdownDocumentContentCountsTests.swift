import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDocumentContentCountsTests: XCTestCase {
    func testHeadingContentWordCountExcludesHash() {
        let document = MarkdownDocument(
            displayName: "Note.md",
            text: "# Hello world",
            fileURL: nil,
            savedText: "# Hello world",
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(document.contentWordCount, 2)
    }

    func testBoldContentCharacterCountExcludesAsterisks() {
        let document = MarkdownDocument(
            displayName: "Note.md",
            text: "**bold**",
            fileURL: nil,
            savedText: "**bold**",
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(document.contentCharacterCount, 4)
    }
}

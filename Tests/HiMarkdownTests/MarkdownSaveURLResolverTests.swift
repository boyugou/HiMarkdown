import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSaveURLResolverTests: XCTestCase {
    func testDefaultFileNameKeepsExistingMarkdownExtension() {
        let document = MarkdownDocument(
            displayName: "Draft.markdown",
            text: "",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(MarkdownSaveURLResolver.defaultFileName(for: document), "Draft.markdown")
    }

    func testDefaultFileNameAddsMarkdownExtensionWhenMissing() {
        let document = MarkdownDocument(
            displayName: "Draft",
            text: "",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(MarkdownSaveURLResolver.defaultFileName(for: document), "Draft.md")
    }

    func testDefaultFileNameFallsBackForBlankDisplayName() {
        let document = MarkdownDocument(
            displayName: "  ",
            text: "",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        XCTAssertEqual(MarkdownSaveURLResolver.defaultFileName(for: document), "Untitled.md")
    }

    func testSaveURLKeepsSupportedMarkdownExtension() {
        let url = URL(fileURLWithPath: "/Users/example/Notes/Draft.mdown")

        XCTAssertEqual(MarkdownSaveURLResolver.saveURL(for: url), url)
    }

    func testSaveURLAddsMarkdownExtensionWhenMissing() {
        let url = URL(fileURLWithPath: "/Users/example/Notes/Draft")

        XCTAssertEqual(
            MarkdownSaveURLResolver.saveURL(for: url),
            URL(fileURLWithPath: "/Users/example/Notes/Draft.md")
        )
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class SaveDocumentPanelPresenterTests: XCTestCase {
    func testSelectedURLUsesSaveConfigurationDerivedFromDocument() {
        let expectedURL = URL(fileURLWithPath: "/tmp/Draft.md")
        let document = MarkdownDocument(
            displayName: "Original Name.md",
            text: "# Draft",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
        var receivedConfiguration: MarkdownDocumentPanelConfiguration?
        let presenter = SaveDocumentPanelPresenter { configuration in
            receivedConfiguration = configuration
            return expectedURL
        }

        XCTAssertEqual(presenter.selectedURL(for: document), expectedURL)
        XCTAssertEqual(receivedConfiguration?.title, "Save Markdown Document")
        XCTAssertEqual(receivedConfiguration?.message, "Save this document as a plain Markdown file.")
        XCTAssertEqual(receivedConfiguration?.prompt, "Save")
        XCTAssertEqual(receivedConfiguration?.nameFieldStringValue, "Original Name.md")
        XCTAssertEqual(receivedConfiguration?.allowedContentTypes, [.markdown])
        XCTAssertTrue(receivedConfiguration?.canCreateDirectories == true)
    }

    func testSelectedURLReturnsNilWhenPanelIsCancelled() {
        let presenter = SaveDocumentPanelPresenter { _ in nil }

        XCTAssertNil(presenter.selectedURL(for: .empty))
    }
}

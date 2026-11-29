import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class OpenDocumentPanelPresenterTests: XCTestCase {
    func testSelectedURLUsesMarkdownOpenConfiguration() {
        let expectedURL = URL(fileURLWithPath: "/tmp/Notes.md")
        var receivedConfiguration: MarkdownDocumentPanelConfiguration?
        let presenter = OpenDocumentPanelPresenter { configuration in
            receivedConfiguration = configuration
            return expectedURL
        }

        XCTAssertEqual(presenter.selectedURL(), expectedURL)
        XCTAssertEqual(receivedConfiguration?.title, MarkdownDocumentPanelConfiguration.open.title)
        XCTAssertEqual(receivedConfiguration?.message, MarkdownDocumentPanelConfiguration.open.message)
        XCTAssertEqual(receivedConfiguration?.prompt, MarkdownDocumentPanelConfiguration.open.prompt)
        XCTAssertEqual(receivedConfiguration?.allowedContentTypes, MarkdownDocumentPanelConfiguration.open.allowedContentTypes)
        XCTAssertEqual(receivedConfiguration?.allowsMultipleSelection, MarkdownDocumentPanelConfiguration.open.allowsMultipleSelection)
        XCTAssertEqual(receivedConfiguration?.canChooseDirectories, MarkdownDocumentPanelConfiguration.open.canChooseDirectories)
        XCTAssertEqual(receivedConfiguration?.canChooseFiles, MarkdownDocumentPanelConfiguration.open.canChooseFiles)
    }

    func testSelectedURLReturnsNilWhenPanelIsCancelled() {
        let presenter = OpenDocumentPanelPresenter { _ in nil }

        XCTAssertNil(presenter.selectedURL())
    }
}

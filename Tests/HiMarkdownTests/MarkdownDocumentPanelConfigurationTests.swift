import UniformTypeIdentifiers
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownDocumentPanelConfigurationTests: XCTestCase {
    func testOpenConfigurationUsesNativeMarkdownDocumentCopy() {
        let configuration = MarkdownDocumentPanelConfiguration.open

        XCTAssertEqual(configuration.title, "Open Markdown Document")
        XCTAssertEqual(configuration.message, "Choose a Markdown or plain text file to edit in Hi Markdown.")
        XCTAssertEqual(configuration.prompt, "Open")
        XCTAssertEqual(configuration.allowedContentTypes, [.markdown, .plainText])
        XCTAssertFalse(configuration.allowsMultipleSelection)
        XCTAssertFalse(configuration.canChooseDirectories)
        XCTAssertTrue(configuration.canChooseFiles)
    }

    func testSaveConfigurationUsesDefaultMarkdownFileNameAndProductCopy() {
        let configuration = MarkdownDocumentPanelConfiguration.save(defaultFileName: "Draft.md")

        XCTAssertEqual(configuration.title, "Save Markdown Document")
        XCTAssertEqual(configuration.message, "Save this document as a plain Markdown file.")
        XCTAssertEqual(configuration.prompt, "Save")
        XCTAssertEqual(configuration.nameFieldStringValue, "Draft.md")
        XCTAssertEqual(configuration.allowedContentTypes, [.markdown])
        XCTAssertTrue(configuration.canCreateDirectories)
    }
}

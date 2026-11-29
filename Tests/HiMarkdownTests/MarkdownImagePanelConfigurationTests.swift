import UniformTypeIdentifiers
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImagePanelConfigurationTests: XCTestCase {
    func testImageSelectionConfigurationUsesNativeProductCopy() {
        let configuration = MarkdownImagePanelConfiguration.openImage

        XCTAssertEqual(configuration.title, "Insert Image")
        XCTAssertEqual(configuration.message, "Choose an image file to reference from this Markdown document.")
        XCTAssertEqual(configuration.prompt, "Insert")
        XCTAssertEqual(configuration.allowedContentTypes, [.image])
        XCTAssertFalse(configuration.allowsMultipleSelection)
        XCTAssertFalse(configuration.canChooseDirectories)
        XCTAssertTrue(configuration.canChooseFiles)
    }
}

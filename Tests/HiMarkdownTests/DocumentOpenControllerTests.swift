import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class DocumentOpenControllerTests: XCTestCase {
    func testSuccessfulOpenReturnsLoadedDocumentWithoutAlert() {
        let url = URL(fileURLWithPath: "/tmp/Notes.md")
        let loaded = MarkdownDocument(
            displayName: "Notes.md",
            text: "# Notes\n",
            fileURL: url,
            savedText: "# Notes\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 1)
        )
        let controller = DocumentOpenController(loadDocument: { requestedURL in
            XCTAssertEqual(requestedURL, url)
            return loaded
        })

        let result = controller.open(url)

        XCTAssertEqual(result.document, loaded)
        XCTAssertNil(result.alert)
    }

    func testOpenFailureReturnsDocumentAlertWithoutDocument() {
        let url = URL(fileURLWithPath: "/tmp/Missing.md")
        let controller = DocumentOpenController(loadDocument: { _ in
            throw CocoaError(.fileReadNoSuchFile)
        })

        let result = controller.open(url)

        XCTAssertNil(result.document)
        XCTAssertEqual(result.alert?.title, "Document Error")
        XCTAssertTrue(result.alert?.message.contains("Could not open Missing.md:") == true)
    }
}
